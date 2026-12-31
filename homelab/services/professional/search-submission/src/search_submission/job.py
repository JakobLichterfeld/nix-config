"""One run: read the site, serve each search engine, send the mail.

The steps after reading the site do not depend on each other. Each one records its progress
right away, so whatever fails is simply still due in the next run.
"""

import traceback
from collections.abc import Callable
from dataclasses import dataclass
from pathlib import Path
from typing import Protocol

from . import model
from .engines import AccessError, EngineError
from .mailer import MailError, compose
from .model import Engine, Inspection, LastReading, Page, Report
from .site import PageError, Reading, Site, SitemapError
from .store import Store

GOOGLE_QUERIES_PER_DAY = 2000
MAX_FAILED_INSPECTIONS = 3

# Three times this, the pauses and the time of the engines stay well below the TimeoutStartSec
# of the unit.
READING_LIMIT_MS = 10 * 60 * 1000

# Before the second and the third attempt of a run, so that a passing failure raises no alarm.
RETRY_PAUSES_SECONDS = (5 * 60, 5 * 60)


def max_inspections(interval_hours: int) -> int:
    """How many pages one attempt may ask Google about.

    A whole day stays within the quota even if every run needs all its attempts. What is left
    over comes first in the next one.
    """
    attempts = len(RETRY_PAUSES_SECONDS) + 1
    return GOOGLE_QUERIES_PER_DAY * interval_hours // 24 // attempts


class BingApi(Protocol):
    def submit_urls(self, urls: list[str]) -> None: ...
    def submit_sitemap(self, url: str) -> None: ...


class GoogleApi(Protocol):
    def submit_sitemap(self, url: str) -> None: ...
    def inspect(self, url: str) -> Inspection: ...


class MailApi(Protocol):
    def send(self, subject: str, text: str) -> None: ...


@dataclass(frozen=True)
class Services:
    """The outside world. A missing key fails only the step that needs it, so what needs one
    comes as a factory."""

    site: Site
    bing: Callable[[], BingApi]
    google: Callable[[], GoogleApi]
    mailer: MailApi
    now: Callable[[], int]
    list_url: str
    max_inspections: int


@dataclass(frozen=True)
class SiteUpdate:
    pages: list[Page]  # all known pages, updated
    reading: LastReading
    settled: tuple[Engine, ...]  # engines that already have all these pages
    report: Report


def update_pages(
    known: list[Page], last: LastReading | None, services: Services
) -> SiteUpdate:
    """Compares the site with the known pages, without storing anything.

    `last` is None for the first reading. It needs no complete site: a page that could not be
    read joins as soon as it can be.
    """
    settled = model.SETTLED_AT_START if last is None else ()
    last = last or model.NEVER_READ
    deadline = services.now() + READING_LIMIT_MS
    reading: Reading = services.site.read(deadline)
    now = services.now()
    report = reading.report
    pages = {page.url: page for page in known}
    unread = set(reading.unread_locs)
    seen = model.merge_observations(reading.observations)
    for url, observation in seen.items():
        previous = pages.get(url)
        if previous and previous.loc in unread:
            # Several entries share this URL and the newest one is missing in this run. An
            # older one in its place would look like another version.
            continue
        absent_until = last.absent_until(observation.loc)
        pages[url] = model.observe(previous, observation, now, absent_until)
    if not pages:
        # Not stored as a reading, so the next one is still the first.
        raise SitemapError(
            report.faults[0] if report.faults else "sitemap: no usable page"
        )
    candidates = model.vanished(known, seen, unread)
    failures = {}
    for position, page in enumerate(candidates):
        if services.now() > deadline:
            rest = {page.url for page in candidates[position:]}
            report.unchecked |= rest
            report.faults.append(
                f"site: too slow, missing pages not checked: {len(rest)}"
            )
            break
        try:
            if services.site.is_gone(page.url):
                pages[page.url] = model.remove(page, now)
        except PageError as error:
            failures[page.url] = str(error)
    report.add_failures(failures, sum(not page.removed for page in known))
    missed = {loc: last.absent_until(loc) for loc in reading.unread_locs}
    return SiteUpdate(list(pages.values()), LastReading(now, missed), settled, report)


def with_retries(
    attempt: Callable[[], Report], sleep: Callable[[float], None]
) -> Report:
    """Repeats an attempt while the service does not work. Returns the report of the last one."""
    report = attempt()
    for pause in RETRY_PAUSES_SECONDS:
        if not report.faults:
            break
        sleep(pause)
        report = attempt()
    return report


def run(store: Store, services: Services) -> Report:
    """Does everything that is due and returns what went wrong, also stored for the list."""
    try:
        update = update_pages(store.pages(), store.last_reading(), services)
        store.save_reading(update.pages, update.reading, update.settled)
        store.save_site_problems(
            update.report.page_problems, update.report.unchecked, services.now()
        )
    except SitemapError as error:
        report = Report([str(error)])
    except Exception as error:  # noqa: BLE001 - the fault has to reach the web list
        report = Report([_unexpected("site", error)])
    else:
        report = update.report
        _guarded("Bing", report, lambda: _serve_bing(store, services, report))
        _guarded("Google", report, lambda: _serve_google(store, services, report))
        _guarded("Mail", report, lambda: _send_mail(store, services))
    store.save_run(report.faults, services.now())
    return report


def _guarded(name: str, report: Report, step: Callable[[], None]) -> None:
    """Runs a step so that its failure does not stop the others."""
    try:
        step()
    except (EngineError, MailError) as error:
        report.faults.append(f"{name}: {error}")
    except Exception as error:  # noqa: BLE001 - the other steps must still run
        report.faults.append(_unexpected(name, error))


def _unexpected(name: str, error: Exception) -> str:
    """Describes a bug. Its message could contain anything, the place is enough to find it."""
    place = traceback.extract_tb(error.__traceback__)[-1]
    where = f"{Path(place.filename).name}:{place.lineno}"
    return f"{name}: unexpected error ({type(error).__name__} in {where})"


def _serve_bing(store: Store, services: Services, report: Report) -> None:
    due = model.open_pages(store.pages(), store.done(Engine.BING))
    sitemap = _due_sitemap(store, Engine.BING)
    if not due and sitemap is None:
        return
    bing = services.bing()
    if due:
        try:
            bing.submit_urls([page.url for page in due])
        except EngineError as error:
            report.faults.append(f"Bing: {error}")
        else:
            for page in due:
                store.mark_done(Engine.BING, page, services.now())
    if sitemap is not None:
        bing.submit_sitemap(services.site.sitemap_url)
        store.save_submitted_sitemap(Engine.BING, sitemap)


def _serve_google(store: Store, services: Services, report: Report) -> None:
    due = model.open_pages(store.pages(), store.done(Engine.GOOGLE))
    sitemap = _due_sitemap(store, Engine.GOOGLE)
    if not due and sitemap is None:
        return
    google = services.google()
    if sitemap is not None:
        try:
            google.submit_sitemap(services.site.sitemap_url)
        except AccessError:
            raise
        except EngineError as error:
            report.faults.append(f"Google: {error}")
        else:
            store.save_submitted_sitemap(Engine.GOOGLE, sitemap)

    checked = store.inspections()
    due.sort(key=lambda page: checked[page.url].asked_at if page.url in checked else 0)
    failed = 0
    for page in due[: services.max_inspections]:
        try:
            inspection = google.inspect(page.url)
        except AccessError:
            raise
        except EngineError as error:
            problem = f"Google: {error}"
            store.save_failed_inspection(page.url, problem, services.now())
            report.add_page_problem(page.url, problem)
            failed += 1
            if failed == MAX_FAILED_INSPECTIONS:
                report.faults.append(f"Google: gave up after {failed} failed queries")
                break
            continue
        store.save_inspection(page.url, inspection, services.now())
        if model.google_has(page, inspection):
            store.mark_done(Engine.GOOGLE, page, services.now())


def _due_sitemap(store: Store, engine: Engine) -> str | None:
    """The fingerprint of the sitemap if the engine should read it again."""
    fingerprint = model.sitemap_fingerprint(store.pages())
    return None if store.submitted_sitemap(engine) == fingerprint else fingerprint


def _send_mail(store: Store, services: Services) -> None:
    now = services.now()
    pages = store.pages()
    due = {
        engine: model.open_pages(pages, store.done(engine)) for engine in model.TICKABLE
    }
    entries = [(engine, page.url) for engine in due for page in due[engine]]
    problems = model.lasting(store.page_problems(), now)
    kind = model.mail_due(
        [*entries, *problems],
        store.announced().union(problem for problem in problems if problem.announced),
        store.last_mail(),
        now,
    )
    if kind is None:
        return
    counts = {engine: len(pages) for engine, pages in due.items()}
    affected = len({problem.url for problem in problems})
    services.mailer.send(*compose(kind, counts, affected, services.list_url))
    store.save_mail(entries, problems, services.now())
