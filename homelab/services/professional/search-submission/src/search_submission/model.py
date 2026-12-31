"""Decides what is due for which search engine.

Pure by design: no network, no storage and no clock, the current time is an argument.
All times are milliseconds since the epoch, the unit of the change dates of the site.
"""

import hashlib
from collections.abc import Hashable, Iterable, Mapping
from dataclasses import dataclass, field, replace
from enum import StrEnum
from urllib.parse import urlsplit


class Engine(StrEnum):
    BING = "bing"
    GOOGLE = "google"
    BRAVE = "brave"


# Engines whose entries a person can close in the web list.
TICKABLE = (Engine.BRAVE, Engine.GOOGLE)

# Engines that need no submission of the pages found by the very first reading. The first run
# hands the whole sitemap to Bing anyway. Google is asked what it has, and Brave has no other
# way to learn about a page.
SETTLED_AT_START = (Engine.BING,)

# Where a problem with a page was noticed, unless it was an engine.
SITE = "site"

REMINDER_AFTER_MS = 7 * 24 * 60 * 60 * 1000

# A problem with a page is worth a mail if it is still there this long after it was noticed,
# so in a later run. Many pass by themselves.
PROBLEM_PATIENCE_MS = 30 * 60 * 1000

# A permanent redirect or a missing page. A temporary redirect is no removal.
GONE_STATUSES = frozenset({301, 308, 404, 410})


@dataclass(frozen=True)
class Observation:
    """A page as the site serves it right now."""

    url: str  # canonical URL, the one that gets submitted
    loc: str  # its entry in the sitemap
    title: str
    updated_on: int


@dataclass(frozen=True)
class LastReading:
    """When the site was last read, and what was missed at that time."""

    at: int
    # Sitemap entries that could not be read, with the time of the last reading without them
    unread: Mapping[str, int]

    def absent_until(self, loc: str) -> int:
        """The last time the entry was certainly not on the site, if it is a new one."""
        return self.unread.get(loc, self.at)


# Before the first reading: no page is known to have been absent.
NEVER_READ = LastReading(0, {})


@dataclass(frozen=True)
class Page:
    """The latest known version of a page.

    `revision` identifies the version and only ever grows. It equals `updated_on` unless that
    would not tell the version apart from an earlier one: a removal, a page that came back or
    a restored older version get the time of discovery instead.
    """

    url: str
    loc: str
    title: str
    updated_on: int
    removed: bool
    revision: int


@dataclass(frozen=True)
class Inspection:
    """What Google reports about a URL."""

    last_crawl: int | None
    fetched: bool
    coverage: str
    link: str | None


@dataclass(frozen=True)
class PageProblem:
    """What keeps a single page from being handled.

    Only its source can tell that it is solved: a page Google fails for can be fine on the site.
    """

    source: str  # SITE or the engine
    url: str
    text: str
    since: int
    announced: bool  # the person got a mail about it


@dataclass
class Report:
    """What went wrong in a run.

    Faults mean that the service itself does not work. They fail the run, which raises the
    alarm. Problems with single pages only go to the web list and the mail.
    """

    faults: list[str] = field(default_factory=list)
    page_problems: dict[str, str] = field(default_factory=dict)  # by URL
    # Pages the site was not asked about, or not in a way that says something about them. What
    # is known about them stays.
    unchecked: set[str] = field(default_factory=set)

    def add_page_problem(self, url: str, text: str) -> None:
        known = self.page_problems.get(url)
        self.page_problems[url] = f"{known}; {text}" if known else text

    def add_failures(self, failures: Mapping[str, str], total: int) -> None:
        """Adds what failed for some of `total` pages. If most of them fail, the site does."""
        if len(failures) * 2 > total:
            url, text = next(iter(failures.items()))
            self.faults.append(
                f"site: {len(failures)} of {total} pages fail, first {page_path(url)}: {text}"
            )
            self.unchecked.update(failures)
            return
        for url, text in failures.items():
            self.add_page_problem(url, text)


class Mail(StrEnum):
    FIRST = "first"
    NEW = "new"
    REMINDER = "reminder"


def page_path(url: str) -> str:
    """The URL without the domain, for messages and the list."""
    parts = urlsplit(url)
    return (parts.path or "/") + (f"?{parts.query}" if parts.query else "")


def merge_observations(observations: Iterable[Observation]) -> dict[str, Observation]:
    """One observation per canonical URL, as several sitemap entries can share one."""
    merged: dict[str, Observation] = {}
    for seen in observations:
        known = merged.get(seen.url)
        if known is None or seen.updated_on > known.updated_on:
            merged[seen.url] = seen
    return merged


def observe(
    previous: Page | None, seen: Observation, now: int, absent_until: int = 0
) -> Page:
    """The page after it was seen on the site.

    `absent_until` is the last time the page was not there. It appeared later, even if it was
    written long before: what a search engine did until then does not count for it.
    """
    if previous is None:
        revision = max(seen.updated_on, absent_until)
    elif not previous.removed and seen.updated_on == previous.updated_on:
        revision = previous.revision
    elif not previous.removed and seen.updated_on > previous.revision:
        revision = seen.updated_on
    else:
        revision = max(now, previous.revision + 1)
    return Page(
        url=seen.url,
        loc=seen.loc,
        title=seen.title,
        updated_on=seen.updated_on,
        removed=False,
        revision=revision,
    )


def remove(previous: Page, now: int) -> Page:
    """The page after it was found to be gone."""
    if previous.removed:
        return previous
    return replace(previous, removed=True, revision=max(now, previous.revision + 1))


def vanished(
    known: Iterable[Page], seen_urls: Iterable[str], unread_locs: Iterable[str]
) -> list[Page]:
    """Known pages the site no longer lists.

    Only candidates: whether such a page is really gone is up to the page itself, see
    `is_gone`. A page whose sitemap entry could not be read is no candidate, its canonical URL
    is unknown in this run.
    """
    seen = set(seen_urls)
    unread = set(unread_locs)
    return [
        page
        for page in known
        if not page.removed and page.url not in seen and page.loc not in unread
    ]


def is_gone(status: int, withdrawn: bool) -> bool:
    """Whether the answer of a page proves that it is no longer one for search engines.

    `withdrawn` means that the page itself says so: it forbids indexing or names another page
    as its canonical one.
    """
    return status in GONE_STATUSES or (status == 200 and withdrawn)


def is_open(page: Page, done_revision: int | None) -> bool:
    return done_revision is None or done_revision < page.revision


def open_pages(pages: Iterable[Page], done: Mapping[str, int]) -> list[Page]:
    """Pages with a version the engine does not have yet, longest waiting first."""
    return sorted(
        (page for page in pages if is_open(page, done.get(page.url))),
        key=lambda page: (page.revision, page.url),
    )


def google_has(page: Page, inspection: Inspection) -> bool:
    """Whether Google has crawled the current version of the page."""
    if inspection.last_crawl is None:
        # Never crawled: a removed page is not in the index, any other one is still missing.
        return page.removed
    if inspection.last_crawl < page.revision:
        return False
    # A removed page answers with an error or a redirect, that is what Google has to see.
    return page.removed or inspection.fetched


def sitemap_fingerprint(pages: Iterable[Page]) -> str:
    """Changes whenever the sitemap is worth reading again."""
    digest = hashlib.sha256()
    for page in sorted(pages, key=lambda page: page.url):
        if not page.removed:
            digest.update(f"{page.url}\n{page.revision}\n".encode())
    return digest.hexdigest()


def lasting(problems: Iterable[PageProblem], now: int) -> list[PageProblem]:
    """The problems that did not pass by themselves."""
    return [
        problem for problem in problems if now - problem.since >= PROBLEM_PATIENCE_MS
    ]


def mail_due(
    open_entries: Iterable[Hashable],
    announced: Iterable[Hashable],
    last_mail: int | None,
    now: int,
) -> Mail | None:
    """Which mail to send: one for entries never announced, else a weekly reminder.

    The first one of a state is different. The state is created automatically, so this mail is
    what makes the loss of an earlier one visible.
    """
    entries = set(open_entries)
    if not entries:
        return None
    if last_mail is None:
        return Mail.FIRST
    if entries - set(announced):
        return Mail.NEW
    if now - last_mail >= REMINDER_AFTER_MS:
        return Mail.REMINDER
    return None
