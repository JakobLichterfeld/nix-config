import unittest

from search_submission.fetch import FetchError, Response
from search_submission.model import Report
from search_submission.site import PageError, Site, SitemapError

from .fakes import SITE_URL, FakeFetcher, FakeSite, html, sitemap, url

NEVER = 10**15


class SiteTest(unittest.TestCase):
    def setUp(self):
        self.fetcher = FakeFetcher()
        self.pages = FakeSite(self.fetcher)
        self.site = Site(self.fetcher, SITE_URL, lambda: 42)

    def set_sitemap(self, body, status=200):
        self.fetcher.answers[url("/sitemap.xml")] = Response(status, {}, body)

    def problem_of(self, path="/a"):
        """What keeps the page `path` from being read, next to one that is fine."""
        self.pages.publish("/fine", 100)
        reading = self.site.read(NEVER)
        self.assertEqual([seen.url for seen in reading.observations], [url("/fine")])
        self.assertEqual(reading.unread_locs, [url(path)])
        self.assertEqual(reading.report.faults, [])
        self.assertEqual(list(reading.report.page_problems), [url(path)])
        return reading.report.page_problems[url(path)]

    # --- sitemap

    def test_unusable_sitemaps(self):
        cases = {
            "empty body": Response(200, {}, b""),
            "cut off": Response(200, {}, sitemap([url("/a")])[:-20]),
            "no entries": Response(200, {}, sitemap([])),
            "error page": Response(200, {}, html()),
            "unknown encoding": Response(
                200, {}, b'<?xml version="1.0" encoding="x"?><a/>'
            ),
            "unsupported encoding": Response(
                200, {}, b'<?xml version="1.0" encoding="gb18030"?><a/>'
            ),
            "sitemap index": Response(200, {}, b"<sitemapindex/>"),
            "server error": Response(503, {}, sitemap([url("/a")])),
            "redirect": Response(301, {"location": "x"}, b""),
            "no answer": FetchError("no answer (TimeoutError)"),
            "only foreign entries": Response(
                200, {}, sitemap(["https://example.org/a"])
            ),
        }
        for name, answer in cases.items():
            with self.subTest(name), self.assertRaises(SitemapError):
                self.fetcher.answers[url("/sitemap.xml")] = answer
                self.site.read(NEVER)
        self.set_sitemap(b"<sitemapindex/>")
        with self.assertRaisesRegex(SitemapError, "unexpected format"):
            self.site.read(NEVER)

    def test_every_request_bypasses_the_cache(self):
        self.pages.publish("/a", 100)
        self.site.read(NEVER)
        self.site.is_gone(url("/gone?page=2"))
        self.assertEqual(
            [request[1] for request in self.fetcher.requests],
            [
                url("/sitemap.xml?t=42"),
                url("/a?format=json&t=42"),
                url("/a?t=42"),
                url("/gone?page=2&t=42"),
            ],
        )

    def test_foreign_entries_are_dropped_and_reported(self):
        self.pages.publish("/a", 100)
        foreign = [
            "https://example.org/a",
            "http://example.com/a",
            "https://example.com.evil.test/a",
            "https://user@example.com/a",
            "https://example.com:8443/a",
            "https://[broken/a",
            "",
        ]
        self.set_sitemap(sitemap([url("/a"), *foreign]))
        reading = self.site.read(NEVER)
        self.assertEqual([seen.url for seen in reading.observations], [url("/a")])
        self.assertEqual(
            reading.report.page_problems,
            {url("/sitemap.xml"): "entries outside this domain: 7"},
        )

    def test_repeated_entry_is_read_once(self):
        self.pages.publish("/a", 100)
        self.set_sitemap(sitemap([url("/a"), url("/a")]))
        self.assertEqual(len(self.site.read(NEVER).observations), 1)

    # --- pages

    def test_post_and_page(self):
        self.pages.publish("/blog/a", 100, title="A <title>")
        self.pages.publish("/contact", 200, item=False)
        post, page = self.site.read(NEVER).observations
        self.assertEqual((post.title, post.updated_on), ("A <title>", 100))
        self.assertEqual(page.updated_on, 200)

    def test_title_is_plain_text(self):
        self.pages.publish("/a", 100, title=" My way&nbsp;to &amp; from\n<b> ")
        (seen,) = self.site.read(NEVER).observations
        self.assertEqual(seen.title, "My way to & from <b>")

    def test_unusable_title_is_left_out(self):
        self.pages.publish("/a", 100, title=["x"])
        (seen,) = self.site.read(NEVER).observations
        self.assertEqual(seen.title, "")

    def test_only_the_matching_tags_count(self):
        others = (
            '<meta charset="utf-8"><meta name><link rel><link>'
            '<link rel="stylesheet" href="/style">'
            '<a rel="canonical" href="/link"></a>'
            '<meta name="description" content="none, noindex">'
            '<link name="robots" content="noindex">'
        )
        self.pages.publish("/a", 100)
        self.fetcher.answers[url("/a")] = Response(200, {}, html(None, others))
        (seen,) = self.site.read(NEVER).observations
        self.assertEqual(seen.url, url("/a"))

    def test_first_canonical_and_strictest_robots_tag_count(self):
        self.pages.publish("/a", 100, head='<link rel="canonical" href="/other">')
        (seen,) = self.site.read(NEVER).observations
        self.assertEqual(seen.url, url("/a"))
        head = (
            '<meta name="robots" content="noindex"><meta name="robots" content="all">'
        )
        self.pages.publish("/a", 100, head=head)
        self.assertEqual(self.site.read(NEVER).observations, [])

    def test_canonical_url_is_submitted(self):
        for canonical in ("https://example.com", "https://EXAMPLE.com/", "/"):
            with self.subTest(canonical):
                self.pages.publish("/start", 100, canonical=canonical)
                (seen,) = self.site.read(NEVER).observations
                self.assertEqual((seen.url, seen.loc), (url("/"), url("/start")))

    def test_page_without_canonical_counts_as_its_own(self):
        self.pages.publish("/a", 100)
        self.fetcher.answers[url("/a")] = Response(200, {}, html())
        (seen,) = self.site.read(NEVER).observations
        self.assertEqual(seen.url, url("/a"))

    def test_non_ascii_paths_have_one_spelling(self):
        self.pages.publish("/a", 100, canonical="https://example.com/caf%C3%A9")
        self.pages.publish("/b", 100, canonical="https://example.com/café")
        self.assertEqual(
            {seen.url for seen in self.site.read(NEVER).observations},
            {url("/caf%C3%A9")},
        )

    def test_foreign_canonical_is_a_problem(self):
        self.pages.publish("/a", 100, canonical="https://example.org/a")
        self.assertIn("canonical", self.problem_of())

    def test_noindex_page_is_left_out(self):
        variants = [
            {"head": '<meta name="robots" content="NOINDEX, follow">'},
            {"head": '<META NAME="googlebot" CONTENT="none">'},
        ]
        for variant in variants:
            with self.subTest(variant):
                self.pages.publish("/a", 100, **variant)
                reading = self.site.read(NEVER)
                self.assertEqual((reading.observations, reading.report), ([], Report()))

    def test_noindex_header_counts_too(self):
        self.pages.publish("/a", 100)
        self.fetcher.answers[url("/a")] = Response(
            200, {"x-robots-tag": "googlebot: noindex"}, html()
        )
        self.assertEqual(self.site.read(NEVER).observations, [])

    def test_harmless_robots_rules_do_not_forbid_the_index(self):
        rules = (
            "max-image-preview:none",
            "index, max-image-preview: none, max-snippet:0",
            "unavailable_after: 2030-01-01",
            "nofollow, noarchive",
        )
        for rule in rules:
            for head, headers in (
                (f'<meta name="robots" content="{rule}">', {}),
                ("", {"x-robots-tag": rule}),
                ("", {"x-robots-tag": f"googlebot: {rule}"}),
            ):
                with self.subTest(head=head, headers=headers):
                    self.pages.publish("/a", 100)
                    answer = Response(200, headers, html(None, head))
                    self.fetcher.answers[url("/a")] = answer
                    self.assertEqual(len(self.site.read(NEVER).observations), 1)

    def test_header_rules_for_other_crawlers_do_not_count(self):
        cases = {
            "otherbot: noindex": 1,
            "otherbot: nofollow, noindex": 1,
            "googlebot: nofollow, otherbot: noindex": 1,
            "otherbot: noindex, googlebot: noindex": 0,
            "max-image-preview: none, noindex": 0,
            "noindex nofollow": 0,
        }
        for rules, pages in cases.items():
            with self.subTest(rules):
                self.pages.publish("/a", 100)
                self.fetcher.answers[url("/a")] = Response(
                    200, {"x-robots-tag": rules}, html()
                )
                self.assertEqual(len(self.site.read(NEVER).observations), pages)

    def test_missing_change_date_is_a_problem(self):
        self.pages.publish("/a", 100)
        bodies = [
            b"{}",
            b"[]",
            b"null",
            b'{"item": {}}',
            b'{"item": {"updatedOn": null}}',
            b'{"item": {"updatedOn": "2026-01-01"}}',
            b'{"item": {"updatedOn": true}}',
            b'{"item": {"updatedOn": 0}}',
        ]
        for body in bodies:
            with self.subTest(body):
                self.fetcher.answers[url("/a#data")] = Response(200, {}, body)
                self.assertIn("updatedOn", self.problem_of())
        for body in (b"<html>", b"[" * 200_000):
            self.fetcher.answers[url("/a#data")] = Response(200, {}, body)
            self.assertIn("JSON", self.problem_of())

    def test_error_with_page_data_is_a_problem(self):
        self.pages.publish("/a", 100)
        body = self.fetcher.answers[url("/a#data")].body
        self.fetcher.answers[url("/a#data")] = Response(500, {}, body)
        self.assertEqual(self.problem_of(), "page data answers with HTTP 500")

    def test_pages_after_the_deadline_are_left_unread(self):
        for path in ("/a", "/b", "/c"):
            self.pages.publish(path, 100)
        # Each request takes 4: the first page starts at 4, the second would start at 12.
        site = Site(self.fetcher, SITE_URL, lambda: 4 * len(self.fetcher.requests))
        reading = site.read(10)
        self.assertEqual([seen.loc for seen in reading.observations], [url("/a")])
        self.assertEqual(reading.unread_locs, [url("/b"), url("/c")])
        self.assertEqual(
            reading.report,
            Report(
                ["site: too slow, pages skipped: 2"],
                unchecked=set(reading.unread_locs),
            ),
        )

    def test_one_broken_page_does_not_hide_the_others(self):
        self.pages.publish("/a", 100)
        self.pages.publish("/b", 100)
        self.fetcher.answers[url("/a")] = Response(500, {}, b"")
        reading = self.site.read(NEVER)
        self.assertEqual([seen.url for seen in reading.observations], [url("/b")])
        self.assertEqual(reading.unread_locs, [url("/a")])
        self.assertEqual(
            reading.report.page_problems, {url("/a"): "answers with HTTP 500"}
        )

    def test_version_is_read_before_the_page(self):
        self.pages.publish("/a", 100)
        self.site.read(NEVER)
        urls = [request[1] for request in self.fetcher.requests[1:]]
        self.assertEqual(urls, [url("/a?format=json&t=42"), url("/a?t=42")])

    # --- removal

    def test_removal_needs_proof(self):
        def answer(status, head=""):
            self.fetcher.answers[url("/a")] = Response(status, {}, html(None, head))

        for status in (301, 404, 410):
            answer(status)
            self.assertTrue(self.site.is_gone(url("/a")))
        answer(200, '<meta name="robots" content="noindex">')
        self.assertTrue(self.site.is_gone(url("/a")))
        self.fetcher.answers[url("/a")] = Response(200, {}, html(url("/")))
        self.assertTrue(self.site.is_gone(url("/a")), "another page took its place")
        self.fetcher.answers[url("/a")] = Response(
            200, {}, html("https://example.org/")
        )
        with self.assertRaisesRegex(PageError, "canonical URL is outside this domain"):
            self.site.is_gone(url("/a"))
        for status in (200, 302, 401, 503):
            answer(status)
            with self.subTest(status), self.assertRaises(PageError):
                self.site.is_gone(url("/a"))
        self.fetcher.answers[url("/a")] = FetchError("no answer")
        with self.assertRaises(PageError):
            self.site.is_gone(url("/a"))


if __name__ == "__main__":
    unittest.main()
