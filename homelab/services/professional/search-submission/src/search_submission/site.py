"""Reads the pages of the site."""

import html
import json
import xml.etree.ElementTree as ET
from collections.abc import Callable
from dataclasses import dataclass
from html.parser import HTMLParser
from urllib.parse import quote, urljoin, urlsplit

from .fetch import Fetcher, FetchError, Response
from .model import Observation, Report, is_gone

SITEMAP_NAMESPACE = "{http://www.sitemaps.org/schemas/sitemap/0.9}"

# https://developers.google.com/search/docs/crawling-indexing/robots-meta-tag
ROBOTS_RULES_WITH_VALUE = (
    "max-snippet",
    "max-image-preview",
    "max-video-preview",
    "unavailable_after",
)


class SitemapError(Exception):
    """The sitemap is unusable, so nothing can be said about any page."""


class PageError(Exception):
    """One page could not be judged."""


@dataclass(frozen=True)
class Reading:
    """The outcome of reading the whole site."""

    observations: list[Observation]
    unread_locs: list[str]
    report: Report


class _Head(HTMLParser):
    def __init__(self):
        super().__init__()
        self.canonical: str | None = None
        self.noindex = False

    def handle_starttag(self, tag: str, attrs: list[tuple[str, str | None]]) -> None:
        values = {name: value or "" for name, value in attrs}
        if tag == "link" and "canonical" in values.get("rel", "").lower().split():
            self.canonical = self.canonical or values.get("href", "").strip()
        elif tag == "meta" and values.get("name", "").lower() in (
            "robots",
            "googlebot",
        ):
            self.noindex = self.noindex or _forbids_index(values.get("content", ""))


def _forbids_index(rules: str) -> bool:
    """Reads the rules of a robots meta tag or of an X-Robots-Tag header.

    In the header, the name of a crawler can stand in front of the rules that are only for it.
    """
    crawler = "googlebot"  # rules without a name are for every crawler
    for part in rules.lower().split(","):
        name, colon, rule = (text.strip() for text in part.partition(":"))
        if name in ROBOTS_RULES_WITH_VALUE:
            continue
        if colon:
            crawler = name
        else:
            rule = name
        if crawler == "googlebot" and {"noindex", "none"} & set(rule.split()):
            return True
    return False


def _parse_head(response: Response) -> _Head:
    head = _Head()
    head.feed(response.body.decode("utf-8", errors="replace"))
    head.noindex = head.noindex or _forbids_index(
        response.headers.get("x-robots-tag", "")
    )
    return head


class Site:
    def __init__(self, fetcher: Fetcher, site_url: str, now: Callable[[], int]):
        self._fetcher = fetcher
        self._origin = site_url.rstrip("/")
        self._now = now

    @property
    def sitemap_url(self) -> str:
        return f"{self._origin}/sitemap.xml"

    def read(self, deadline: int) -> Reading:
        """Reads every page of the sitemap. Raises SitemapError if there is no usable one.

        Pages not reached by the deadline count as unread: a site that hardly answers must not
        use up the time the search engines need.
        """
        locs, foreign = self._read_sitemap()
        report = Report()
        if foreign:
            report.add_page_problem(
                self.sitemap_url, f"entries outside this domain: {foreign}"
            )
        observations, unread, failures = [], [], {}
        for position, loc in enumerate(locs):
            if self._now() > deadline:
                rest = locs[position:]
                unread += rest
                report.unchecked.update(rest)
                report.faults.append(f"site: too slow, pages skipped: {len(rest)}")
                break
            try:
                seen = self._read_page(loc)
            except PageError as error:
                unread.append(loc)
                failures[loc] = str(error)
            else:
                if seen is not None:
                    observations.append(seen)
        report.add_failures(failures, len(locs))
        return Reading(observations, unread, report)

    def is_gone(self, url: str) -> bool:
        """Whether a page the site no longer lists is really gone. PageError if unclear."""
        response = self._get(url)
        withdrawn = False
        if response.status == 200:
            head = _parse_head(response)
            canonical = self._canonical(url, head)
            if canonical is None and not head.noindex:
                raise PageError(
                    "missing in the sitemap, and its canonical URL is outside this domain"
                )
            withdrawn = head.noindex or canonical != url
        if is_gone(response.status, withdrawn):
            return True
        if response.status == 200:
            raise PageError("missing in the sitemap, but still reachable and indexable")
        raise PageError(
            f"missing in the sitemap and answers with HTTP {response.status}"
        )

    def _read_sitemap(self) -> tuple[list[str], int]:
        """The entries of the own domain, and how many others there are."""
        try:
            response = self._request(self.sitemap_url)
        except FetchError as error:
            raise SitemapError(f"sitemap: {error}") from None
        if response.status != 200:
            raise SitemapError(f"sitemap answers with HTTP {response.status}")
        try:
            root = ET.fromstring(response.body)
        except (ET.ParseError, LookupError, ValueError):
            # the latter two for an encoding that is unknown or not supported
            raise SitemapError("sitemap is not valid XML") from None
        if root.tag != f"{SITEMAP_NAMESPACE}urlset":
            raise SitemapError("sitemap has an unexpected format")

        locs: dict[str, None] = {}  # a dict keeps the order and drops duplicates
        foreign = 0
        for entry in root.iterfind(f"{SITEMAP_NAMESPACE}url/{SITEMAP_NAMESPACE}loc"):
            loc = self._own_url((entry.text or "").strip())
            if loc is None:
                foreign += 1
            else:
                locs[loc] = None
        if not locs:
            raise SitemapError("sitemap contains no page of this domain")
        return list(locs), foreign

    def _read_page(self, loc: str) -> Observation | None:
        """The page behind a sitemap entry, or None if it must not be indexed."""
        # The version comes first: a change between the two requests then looks newer in the
        # next run and is submitted again, instead of being taken for the submitted one.
        title, updated_on = self._read_version(loc)
        response = self._get(loc)
        if response.status != 200:
            raise PageError(f"answers with HTTP {response.status}")
        head = _parse_head(response)
        if head.noindex:
            return None
        url = self._canonical(loc, head)
        if url is None:
            raise PageError("canonical URL is outside this domain")
        return Observation(url=url, loc=loc, title=title, updated_on=updated_on)

    def _read_version(self, loc: str) -> tuple[str, int]:
        response = self._get(f"{loc}{'&' if '?' in loc else '?'}format=json")
        if response.status != 200:
            raise PageError(f"page data answers with HTTP {response.status}")
        try:
            data = json.loads(response.body)
        except (ValueError, RecursionError):
            raise PageError("page data is not valid JSON") from None
        # A blog post is an item within a collection, any other page is a collection itself.
        entry = None
        if isinstance(data, dict):
            entry = data.get("item") or data.get("collection")
        updated_on = entry.get("updatedOn") if isinstance(entry, dict) else None
        if type(updated_on) is not int or updated_on <= 0:
            raise PageError("page data contains no change date (updatedOn)")
        title = entry.get("title")
        if not isinstance(title, str):
            title = ""
        # Titles come as HTML text, with entities such as `&nbsp;` or `&amp;`.
        return " ".join(html.unescape(title).split()), updated_on

    def _get(self, url: str) -> Response:
        try:
            return self._request(url)
        except FetchError as error:
            raise PageError(str(error)) from None

    def _request(self, url: str) -> Response:
        """Every request to the site. The parameter bypasses the cache in front of it, whose
        copies can be more than a day old."""
        separator = "&" if "?" in url else "?"
        return self._fetcher.request("GET", f"{url}{separator}t={self._now()}")

    def _canonical(self, url: str, head: _Head) -> str | None:
        """The URL a page wants to be known by, or None if that is not one of the own domain."""
        try:
            return (
                self._own_url(urljoin(url, head.canonical)) if head.canonical else url
            )
        except ValueError:
            return None

    def _own_url(self, url: str) -> str | None:
        """The URL in one fixed spelling, or None if it is not a page of the own domain."""
        try:
            parts = urlsplit(url)
            own = f"{parts.scheme}://{parts.netloc.lower()}" == self._origin
        except ValueError:
            return None
        if not own:
            return None
        # `%` stays as it is, the path may already be encoded
        path = quote(parts.path or "/", safe="/%:@!$&'()*+,;=~")
        query = f"?{quote(parts.query, safe='/%:@!$&()*+,;=~?')}" if parts.query else ""
        return f"{self._origin}{path}{query}"
