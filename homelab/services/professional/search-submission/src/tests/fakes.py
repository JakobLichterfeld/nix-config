"""A site and search engines in memory."""

import json
from urllib.parse import urljoin, urlsplit

from search_submission.fetch import Response
from search_submission.job import Services
from search_submission.model import Inspection
from search_submission.site import Site

SITE_URL = "https://example.com/"
HOUR = 3_600_000
DAY = 24 * HOUR
# 2026-01-05 12:00:00 UTC, a Monday
NOON = 1_767_614_400_000


def url(path: str) -> str:
    return urljoin(SITE_URL, path)


def html(canonical: str | None = None, head: str = "") -> bytes:
    link = f'<link rel="canonical" href="{canonical}"/>' if canonical else ""
    return (
        f"<!doctype html><html><head>{link}{head}</head><body></body></html>".encode()
    )


def sitemap(locs) -> bytes:
    entries = "".join(
        f"<url><loc>{loc}</loc><lastmod>2026-01-05</lastmod></url>" for loc in locs
    )
    return (
        '<?xml version="1.0" encoding="UTF-8"?>'
        f'<urlset xmlns="http://www.sitemaps.org/schemas/sitemap/0.9">{entries}</urlset>'
    ).encode()


NOT_FOUND = Response(404, {}, html())


class FakeFetcher:
    """Answers by URL without the query. A value is a Response, or an exception to raise."""

    def __init__(self):
        self.answers = {}
        self.requests = []

    def request(self, method, url, *, headers=None, body=None):
        self.requests.append((method, url, headers or {}, body))
        parts = urlsplit(url)
        suffix = "#data" if "format=json" in parts.query else ""
        key = f"{parts.scheme}://{parts.netloc}{parts.path}{suffix}"
        answer = self.answers.get(key, NOT_FOUND)
        if isinstance(answer, Exception):
            raise answer
        return answer


class FakeSite:
    """A small site whose pages can be changed between runs."""

    def __init__(self, fetcher: FakeFetcher):
        self.fetcher = fetcher
        self.locs = []

    def publish(
        self, path, updated_on, *, title="Title", canonical=None, head="", item=True
    ):
        loc = url(path)
        if loc not in self.locs:
            self.locs.append(loc)
        entry = {"title": title, "updatedOn": updated_on}
        # a post comes with the collection it belongs to, any other page is one itself
        data = (
            {"collection": {"updatedOn": 1, "title": "Blog"}, "item": entry}
            if item
            else {"collection": entry}
        )
        self.fetcher.answers[loc] = Response(200, {}, html(canonical or loc, head))
        self.fetcher.answers[f"{loc}#data"] = Response(
            200, {}, json.dumps(data).encode()
        )
        self.update_sitemap()

    def unlist(self, path, answer=None):
        """Takes a page out of the sitemap. `answer` is what its URL returns from now on."""
        loc = url(path)
        self.locs.remove(loc)
        if answer is not None:
            self.fetcher.answers[loc] = answer
        self.update_sitemap()

    def delete(self, path):
        self.unlist(path, NOT_FOUND)

    def update_sitemap(self):
        self.fetcher.answers[url("/sitemap.xml")] = Response(
            200, {}, sitemap(self.locs)
        )


class FakeBing:
    def __init__(self):
        self.urls = []
        self.sitemaps = 0
        self.failure = None
        self.sitemap_failure = None

    def submit_urls(self, urls):
        if self.failure:
            raise self.failure
        self.urls.append(list(urls))

    def submit_sitemap(self, url):
        if self.sitemap_failure:
            raise self.sitemap_failure
        self.sitemaps += 1


class FakeGoogle:
    def __init__(self):
        self.crawls = {}
        self.sitemaps = 0
        self.inspected = []
        self.sitemap_failure = None
        self.failures = {}

    def submit_sitemap(self, url):
        if self.sitemap_failure:
            raise self.sitemap_failure
        self.sitemaps += 1

    def inspect(self, url):
        self.inspected.append(url)
        if url in self.failures:
            raise self.failures[url]
        link = "https://search.google.com/search-console/inspect?id=x"
        return Inspection(self.crawls.get(url), url in self.crawls, "Status", link)


class FakeMailer:
    def __init__(self):
        self.mails = []
        self.failure = None

    def send(self, subject, text):
        if self.failure:
            raise self.failure
        self.mails.append((subject, text))


class World:
    """Everything around the job, with a clock that only moves when told to."""

    def __init__(self):
        self.time = NOON
        self.fetcher = FakeFetcher()
        self.site = FakeSite(self.fetcher)
        self.bing = FakeBing()
        self.google = FakeGoogle()
        self.mailer = FakeMailer()
        self.services = Services(
            site=Site(self.fetcher, SITE_URL, lambda: self.time),
            bing=lambda: self.bing,
            google=lambda: self.google,
            mailer=self.mailer,
            now=lambda: self.time,
            list_url="https://list.example.org",
            max_inspections=150,
        )
