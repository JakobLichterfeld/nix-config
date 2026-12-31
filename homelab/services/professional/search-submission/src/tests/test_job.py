"""Whole runs against a site and search engines in memory."""

import tempfile
import unittest
from dataclasses import replace
from pathlib import Path

from search_submission import job, model
from search_submission.engines import AccessError, EngineError
from search_submission.fetch import FetchError, Response
from search_submission.mailer import MailError
from search_submission.model import Engine, page_path
from search_submission.store import Store

from .fakes import DAY, HOUR, NOON, World, url


class JobTest(unittest.TestCase):
    def setUp(self):
        directory = tempfile.TemporaryDirectory()
        self.addCleanup(directory.cleanup)
        self.path = Path(directory.name) / "state.sqlite"
        self.world = World()
        self.world.site.publish("/a", NOON - DAY)
        self.world.site.publish("/b", NOON - DAY)

    def run_job(self, after=6 * HOUR):
        """What went wrong: faults as they are, problems with a page start with `page`."""
        report = self.attempt(after)
        return report.faults + [
            f"page {page_path(where)}: {text}"
            for where, text in report.page_problems.items()
        ]

    def attempt(self, after=0):
        self.world.time += after
        with Store.open(self.path, create=True) as store:
            return job.run(store, self.world.services)

    def stored_problems(self):
        with Store.open(self.path) as store:
            return store.page_problems()

    def page_problems(self):
        return {
            page_path(problem.url): problem.since for problem in self.stored_problems()
        }

    def break_page(self, path):
        """Lets a page fail and returns a function that repairs it."""
        working = self.world.fetcher.answers[url(path)]
        self.world.fetcher.answers[url(path)] = Response(500, {}, b"")
        return lambda: self.world.fetcher.answers.update({url(path): working})

    def open_urls(self, engine):
        with Store.open(self.path) as store:
            due = model.open_pages(store.pages(), store.done(engine))
        return [page.url.removeprefix("https://example.com") for page in due]

    def tick(self, path, engine=Engine.BRAVE):
        with Store.open(self.path) as store:
            (page,) = [page for page in store.pages() if page.url == url(path)]
            return store.tick(engine, page.url, page.revision, self.world.time)

    def settle(self):
        """Everything is submitted, crawled and ticked."""
        self.world.google.crawls = {
            url("/a"): self.world.time,
            url("/b"): self.world.time,
        }
        self.assertEqual(self.run_job(), [])
        self.tick("/a")
        self.tick("/b")
        self.world.bing.urls.clear()
        self.world.mailer.mails.clear()

    def snapshot(self):
        with Store.open(self.path) as store:
            return store.pages(), [store.done(engine) for engine in Engine]

    # --- start

    def test_first_run_needs_no_preparation(self):
        self.world.google.crawls = {url("/a"): NOON, url("/b"): NOON - 2 * DAY}
        self.assertEqual(self.run_job(), [])
        self.assertEqual(self.open_urls(Engine.BRAVE), ["/a", "/b"])
        self.assertEqual(self.open_urls(Engine.GOOGLE), ["/b"])
        self.assertEqual(self.open_urls(Engine.BING), [])
        self.assertEqual(self.world.bing.urls, [])
        self.assertEqual((self.world.bing.sitemaps, self.world.google.sitemaps), (1, 1))

    def test_first_run_is_repeated_until_the_site_answers(self):
        working = dict(self.world.fetcher.answers)
        for locs, problem in (
            ([url("/sitemap.xml")], "sitemap answers with HTTP 503"),
            (
                [url("/a"), url("/b")],
                "site: 2 of 2 pages fail, first /a: answers with HTTP 503",
            ),
        ):
            for loc in locs:
                self.world.fetcher.answers[loc] = Response(503, {}, b"")
            self.assertEqual(self.run_job(), [problem])
            with Store.open(self.path) as store:
                self.assertEqual(store.last_run().faults, [problem])
                self.assertIsNone(store.last_reading())
            self.world.fetcher.answers |= working
        self.assertEqual(self.world.mailer.mails, [])

        self.assertEqual(self.run_job(), [])
        self.assertEqual(self.open_urls(Engine.BRAVE), ["/a", "/b"])
        self.assertEqual(self.world.bing.urls, [])

    def test_unreadable_page_does_not_hold_up_the_first_run(self):
        working = self.world.fetcher.answers[url("/b")]
        self.world.fetcher.answers[url("/b")] = Response(500, {}, b"")
        self.world.google.crawls = {url("/a"): NOON, url("/b"): NOON}
        for _ in range(2):
            self.assertEqual(self.run_job(), ["page /b: answers with HTTP 500"])
        self.assertEqual(self.open_urls(Engine.BRAVE), ["/a"])

        self.world.fetcher.answers[url("/b")] = working
        self.assertEqual(self.run_job(), [])
        self.assertEqual(self.open_urls(Engine.BRAVE), ["/a", "/b"])
        self.assertEqual(self.world.bing.urls, [[url("/b")]])
        # It was there all the time, so the earlier crawl counts.
        self.assertEqual(self.open_urls(Engine.GOOGLE), [])

    def test_lost_state_is_replaced_and_announced(self):
        self.settle()
        self.path.unlink()
        self.assertEqual(self.run_job(), [])
        self.assertEqual(self.open_urls(Engine.BRAVE), ["/a", "/b"])
        self.assertEqual(self.open_urls(Engine.GOOGLE), [])
        self.assertEqual(self.world.bing.urls, [])
        self.assertEqual(self.world.bing.sitemaps, 2)
        ((subject, text),) = self.world.mailer.mails
        self.assertEqual(subject, "New list created: 2 submissions open")
        self.assertIn("its state was lost", text)

    # --- what is due

    def test_quiet_run_does_nothing(self):
        self.settle()
        inspected = len(self.world.google.inspected)
        self.assertEqual(self.run_job(), [])
        self.assertEqual(self.world.bing.urls, [])
        self.assertEqual((self.world.bing.sitemaps, self.world.google.sitemaps), (1, 1))
        self.assertEqual(len(self.world.google.inspected), inspected)
        self.assertEqual(self.world.mailer.mails, [])

    def test_new_changed_and_removed_pages_reach_every_engine(self):
        self.settle()
        self.world.site.publish("/a", NOON + 7 * HOUR)
        self.world.site.publish("/new", NOON + 7 * HOUR)
        self.world.site.delete("/b")
        self.assertEqual(self.run_job(), [])
        self.assertEqual(
            sorted(self.world.bing.urls[0]), [url("/a"), url("/b"), url("/new")]
        )
        self.assertEqual(sorted(self.open_urls(Engine.BRAVE)), ["/a", "/b", "/new"])
        self.assertEqual(sorted(self.open_urls(Engine.GOOGLE)), ["/a", "/b", "/new"])
        self.assertEqual((self.world.bing.sitemaps, self.world.google.sitemaps), (2, 2))

    def test_second_change_on_the_same_day(self):
        self.settle()
        for moment in (NOON + 7 * HOUR, NOON + 8 * HOUR):
            self.world.site.publish("/a", moment)
            self.assertEqual(self.run_job(after=HOUR), [])
        self.assertEqual(self.world.bing.urls, [[url("/a")], [url("/a")]])

    def test_renamed_page(self):
        self.settle()
        self.world.site.unlist("/b", Response(301, {"location": "/c"}, b""))
        self.world.site.publish("/c", NOON + 7 * HOUR)
        self.assertEqual(self.run_job(), [])
        self.assertEqual(sorted(self.world.bing.urls[0]), [url("/b"), url("/c")])

    def test_page_that_comes_back(self):
        self.settle()
        self.world.site.delete("/b")
        self.run_job()
        self.world.site.publish("/b", NOON - DAY)
        self.assertEqual(self.run_job(), [])
        self.assertEqual(self.world.bing.urls, [[url("/b")], [url("/b")]])

    def test_removed_page_leaves_google_once_it_was_crawled(self):
        self.settle()
        self.world.site.delete("/b")
        self.run_job()
        self.assertEqual(self.open_urls(Engine.GOOGLE), ["/b"])
        self.world.google.crawls[url("/b")] = self.world.time + 1
        self.run_job()
        self.assertEqual(self.open_urls(Engine.GOOGLE), [])

    def test_page_that_was_hidden_before_is_not_taken_for_crawled(self):
        self.settle()
        self.world.google.crawls[url("/old")] = NOON - DAY  # still hidden at that time
        self.world.site.publish("/old", NOON - 9 * DAY)
        self.assertEqual(self.run_job(), [])
        self.assertEqual(self.open_urls(Engine.GOOGLE), ["/old"])

    def test_hidden_page_that_first_fails_is_not_taken_for_crawled(self):
        self.settle()
        self.world.google.crawls[url("/old")] = NOON - DAY  # still hidden at that time
        self.world.site.publish("/old", NOON - 9 * DAY)
        working = self.world.fetcher.answers[url("/old")]
        self.world.fetcher.answers[url("/old")] = Response(500, {}, b"")
        for _ in range(2):
            self.assertEqual(len(self.run_job()), 1)
        self.world.fetcher.answers[url("/old")] = working
        self.assertEqual(self.run_job(), [])
        self.assertEqual(self.open_urls(Engine.GOOGLE), ["/old"])

    def test_page_that_becomes_the_start_page(self):
        self.settle()
        self.world.site.publish("/b", NOON - DAY, canonical=url("/"))
        self.assertEqual(self.run_job(), [])
        self.assertEqual(sorted(self.world.bing.urls[0]), [url("/"), url("/b")])
        self.assertEqual(self.run_job(), [])

    # --- doubt about the site

    def test_slow_site_does_not_use_up_the_time_of_the_engines(self):
        self.settle()
        self.world.site.publish("/a", NOON + 7 * HOUR)
        request = self.world.fetcher.request

        def slow(*arguments, **options):
            self.world.time += 4 * 60_000
            return request(*arguments, **options)

        self.world.fetcher.request = slow
        self.assertEqual(self.run_job(), ["site: too slow, pages skipped: 1"])
        self.assertEqual(self.world.bing.urls, [[url("/a")]])

    def test_slow_site_leaves_missing_pages_for_the_next_run(self):
        for path in ("/c", "/d", "/e"):
            self.world.site.publish(path, NOON - DAY)
        self.settle()
        for path in ("/a", "/b"):
            self.world.site.delete(path)
        repair = self.with_a_slow_site(6)  # the sitemap and three pages, but the last
        self.assertEqual(
            self.run_job(), ["site: too slow, missing pages not checked: 2"]
        )
        self.assertEqual(self.world.bing.urls, [])
        repair()
        self.assertEqual(self.run_job(), [])
        self.assertEqual(self.world.bing.urls, [[url("/a"), url("/b")]])

    def test_one_unread_entry_of_a_shared_page_makes_no_new_version(self):
        self.world.site.publish("/a", NOON - DAY, canonical=url("/"))
        self.world.site.publish("/b", NOON - 2 * DAY, canonical=url("/"))
        self.world.google.crawls[url("/")] = NOON
        self.run_job()
        before = self.snapshot()
        self.world.fetcher.answers[url("/a")] = Response(500, {}, b"")
        self.assertEqual(self.run_job(), ["page /a: answers with HTTP 500"])
        self.assertEqual(self.snapshot(), before)

    def test_bug_while_reading_the_site_is_stored(self):
        self.settle()
        self.world.fetcher.answers[url("/sitemap.xml")] = KeyError("SECRETTEXT")
        (problem,) = self.run_job()
        self.assertRegex(problem, r"^site: unexpected error \(KeyError in")
        with Store.open(self.path) as store:
            self.assertEqual(store.last_run().faults, [problem])

    def test_unusable_sitemap_changes_nothing(self):
        self.settle()
        before = self.snapshot()
        for answer in (
            Response(200, {}, b""),
            Response(200, {}, b"<urlset"),
            Response(500, {}, b""),
            FetchError("no answer"),
        ):
            self.world.fetcher.answers[url("/sitemap.xml")] = answer
            self.assertEqual(len(self.run_job()), 1)
            self.assertEqual(self.snapshot(), before)

    def test_incomplete_sitemap_removes_nothing(self):
        self.settle()
        self.world.site.unlist("/b")  # the page itself still answers
        problems = self.run_job()
        self.assertEqual(
            problems,
            ["page /b: missing in the sitemap, but still reachable and indexable"],
        )
        self.assertEqual(self.world.bing.urls, [])

    def test_unreadable_page_neither_changes_nor_stops_the_rest(self):
        self.settle()
        self.world.site.publish("/a", NOON + 7 * HOUR)
        self.world.fetcher.answers[url("/b#data")] = Response(200, {}, b"{}")
        self.assertEqual(len(self.run_job()), 1)
        self.assertEqual(self.world.bing.urls, [[url("/a")]])
        self.assertEqual(self.open_urls(Engine.BRAVE), ["/a"])

    def test_page_hidden_from_search_counts_as_removed(self):
        self.settle()
        head = '<meta name="robots" content="noindex">'
        self.world.site.publish("/b", NOON + 7 * HOUR, head=head)
        self.assertEqual(self.run_job(), [])
        with Store.open(self.path) as store:
            self.assertEqual([p.url for p in store.pages() if p.removed], [url("/b")])

    # --- single pages or the whole site

    def test_problem_with_a_page_is_no_fault(self):
        self.settle()
        self.break_page("/a")
        pauses = []
        report = job.with_retries(self.attempt, pauses.append)
        self.assertEqual(report.faults, [])
        self.assertEqual(report.page_problems, {url("/a"): "answers with HTTP 500"})
        self.assertEqual(pauses, [], "waiting does not help a single page")
        with Store.open(self.path) as store:
            self.assertEqual(store.last_run().faults, [])

    def test_problem_with_a_page_stays_until_it_is_solved(self):
        self.settle()
        repair = self.break_page("/a")
        self.run_job()
        noticed = self.world.time
        self.run_job()
        self.assertEqual(self.page_problems(), {"/a": noticed})
        repair()
        self.assertEqual(self.run_job(), [])
        self.assertEqual(self.page_problems(), {})

    def test_most_pages_failing_is_a_fault(self):
        self.world.site.publish("/c", NOON - DAY)
        self.settle()
        self.break_page("/a")
        self.break_page("/b")
        self.assertEqual(
            self.run_job(),
            ["site: 2 of 3 pages fail, first /a: answers with HTTP 500"],
        )

    def test_most_pages_missing_in_the_sitemap_is_a_fault(self):
        self.world.site.publish("/c", NOON - DAY)
        self.settle()
        self.world.site.unlist("/a")
        self.world.site.unlist("/b")
        (fault,) = self.run_job()
        self.assertRegex(fault, "^site: 2 of 3 pages fail, first /a: missing in the")

    # --- a run that cannot check a page forgets nothing about it

    def assert_problem_survives(self, interrupt, expected_fault):
        """`interrupt` breaks something and returns what repairs it.

        The problem was mailed before. Neither the interrupted run nor the ones after it may
        lose it, change its time or mail it again.
        """
        self.run_job()
        self.run_job()
        before = self.stored_problems()
        self.assertEqual([problem.announced for problem in before], [True])
        self.world.mailer.mails.clear()
        repair = interrupt()
        report = self.attempt(HOUR)
        self.assertEqual(report.faults, [expected_fault])
        self.assertEqual(self.stored_problems(), before)
        repair()
        for _ in range(2):
            self.assertEqual(self.attempt(HOUR).faults, [])
            self.assertEqual(self.stored_problems(), before)
        self.assertNotIn("problem", str(self.world.mailer.mails))

    def without_sitemap(self):
        answers = self.world.fetcher.answers
        working = answers[url("/sitemap.xml")]
        answers[url("/sitemap.xml")] = Response(503, {}, b"")
        return lambda: answers.update({url("/sitemap.xml"): working})

    def with_a_slow_site(self, requests_in_time):
        """The time for reading is up after this many requests."""
        request = self.world.fetcher.request
        in_time = iter(range(requests_in_time))

        def slow(method, address, **options):
            if next(in_time, None) is None:
                self.world.time += job.READING_LIMIT_MS + 1
            return request(method, address, **options)

        self.world.fetcher.request = slow
        return lambda: setattr(self.world.fetcher, "request", request)

    def with_most_pages_failing(self):
        repairs = [self.break_page(path) for path in ("/b", "/c")]
        return lambda: [repair() for repair in repairs]

    def with_most_pages_missing(self):
        listed = list(self.world.site.locs)
        for path in ("/b", "/c"):
            self.world.site.unlist(path)

        def repair():
            self.world.site.locs = listed
            self.world.site.update_sitemap()

        return repair

    def without_a_google_login(self):
        services = self.world.services

        def refused():
            raise AccessError("login: no answer")

        self.world.services = replace(services, google=refused)
        return lambda: setattr(self.world, "services", services)

    def break_google_for(self, path):
        """Google has to be asked about the page, and fails."""
        self.world.site.publish(path, self.world.time + HOUR)
        self.world.google.failures[url(path)] = EngineError("HTTP 500")

    def test_unreadable_page_stays_a_known_problem(self):
        self.world.site.publish("/c", NOON - DAY)
        self.settle()
        self.break_page("/a")
        for interrupt, fault in (
            (self.without_sitemap, "sitemap answers with HTTP 503"),
            (lambda: self.with_a_slow_site(0), "site: too slow, pages skipped: 3"),
            (
                self.with_most_pages_failing,
                "site: 3 of 3 pages fail, first /a: answers with HTTP 500",
            ),
        ):
            with self.subTest(fault):
                self.assert_problem_survives(interrupt, fault)

    def test_page_missing_in_the_sitemap_stays_a_known_problem(self):
        for path in ("/c", "/d", "/e"):
            self.world.site.publish(path, NOON - DAY)
        self.settle()
        self.world.site.unlist("/a")
        for interrupt, fault in (
            (self.without_sitemap, "sitemap answers with HTTP 503"),
            # the sitemap and two requests for each of the four pages in it, but the last
            (
                lambda: self.with_a_slow_site(8),
                "site: too slow, missing pages not checked: 1",
            ),
            (
                self.with_most_pages_missing,
                (
                    "site: 3 of 5 pages fail, first /a: missing in the sitemap, but still"
                    " reachable and indexable"
                ),
            ),
        ):
            with self.subTest(fault):
                self.assert_problem_survives(interrupt, fault)

    def test_page_google_fails_for_stays_a_known_problem(self):
        self.settle()
        self.break_google_for("/a")
        for interrupt, fault in (
            (self.without_sitemap, "sitemap answers with HTTP 503"),
            (self.without_a_google_login, "Google: login: no answer"),
        ):
            with self.subTest(fault):
                self.assert_problem_survives(interrupt, fault)

    def test_google_problem_stays_while_other_pages_use_up_the_attempts(self):
        self.settle()
        self.break_google_for("/a")
        self.run_job()
        noticed = self.world.time
        for path in ("/x", "/y", "/z"):
            self.break_google_for(path)
        self.assertIn("Google: gave up after 3 failed queries", self.run_job())
        self.assertNotIn(url("/a"), self.world.google.inspected[-3:])
        self.assertEqual(self.page_problems()["/a"], noticed)

    def test_google_problem_stays_while_it_is_not_its_turn(self):
        self.settle()
        self.break_google_for("/a")
        self.run_job()
        noticed = self.world.time
        self.world.site.publish("/new", self.world.time)
        self.world.services = replace(self.world.services, max_inspections=1)
        self.assertEqual(self.run_job(), [])
        self.assertEqual(self.world.google.inspected[-1], url("/new"))
        self.assertEqual(self.page_problems(), {"/a": noticed})

    def test_solved_problem_ends_although_something_else_fails(self):
        self.settle()
        repair = self.break_page("/a")
        self.run_job()
        repair()
        self.world.site.publish("/b", self.world.time)
        self.without_a_google_login()
        self.assertEqual(self.run_job(), ["Google: login: no answer"])
        self.assertEqual(self.stored_problems(), [])

    def test_two_problems_with_one_page_end_independently(self):
        self.settle()
        self.break_google_for("/a")
        self.run_job()
        repair = self.break_page("/a")
        self.assertEqual(
            self.run_job(), ["page /a: answers with HTTP 500; Google: HTTP 500"]
        )
        self.assertEqual(
            sorted(problem.text for problem in self.stored_problems()),
            ["Google: HTTP 500", "answers with HTTP 500"],
        )
        self.world.google.failures.clear()
        self.run_job()
        self.assertEqual(
            [problem.text for problem in self.stored_problems()],
            ["answers with HTTP 500"],
        )
        repair()
        self.run_job()
        self.assertEqual(self.stored_problems(), [])

    def test_page_with_two_problems_counts_once_in_the_mail(self):
        self.settle()
        self.break_google_for("/a")
        self.run_job()
        self.break_page("/a")
        self.run_job()
        self.world.mailer.mails.clear()
        self.run_job()
        ((subject, _),) = self.world.mailer.mails
        self.assertIn("1 page with problems", subject)

    def test_ticked_entry_takes_its_google_problem_along(self):
        self.settle()
        self.break_google_for("/a")
        self.run_job()
        self.tick("/a", Engine.BRAVE)
        self.assertEqual(len(self.stored_problems()), 1)
        self.tick("/a", Engine.GOOGLE)
        self.assertEqual(self.stored_problems(), [])

    def test_page_that_never_was_readable_and_is_gone_is_no_problem(self):
        self.settle()
        self.world.site.publish("/draft", NOON)
        self.break_page("/draft")
        self.run_job()
        self.assertEqual(self.page_problems(), {"/draft": self.world.time})
        self.world.site.delete("/draft")
        self.assertEqual(self.run_job(), [])
        self.assertEqual(self.page_problems(), {})

    # --- failing engines

    def test_engines_do_not_stop_each_other(self):
        self.settle()
        self.world.site.publish("/a", NOON + 7 * HOUR)
        self.world.bing.failure = EngineError("quota exceeded")
        self.world.google.sitemap_failure = AccessError("no access")
        problems = self.run_job()
        self.assertEqual(problems, ["Bing: quota exceeded", "Google: no access"])
        self.assertEqual(self.open_urls(Engine.BING), ["/a"])
        self.assertEqual(len(self.world.mailer.mails), 1)

        self.world.bing.failure = self.world.google.sitemap_failure = None
        self.world.google.crawls[url("/a")] = self.world.time
        self.assertEqual(self.run_job(), [])
        self.assertEqual(self.world.bing.urls, [[url("/a")]])
        self.assertEqual(self.open_urls(Engine.GOOGLE), [])

    def test_missing_key_stops_only_its_engine(self):
        self.settle()
        self.world.site.publish("/a", NOON + 7 * HOUR)

        def no_key():
            raise AccessError("no key")

        services = replace(self.world.services, bing=no_key)
        self.world.time += HOUR
        with Store.open(self.path) as store:
            self.assertEqual(job.run(store, services).faults, ["Bing: no key"])
        self.assertEqual(self.world.google.sitemaps, 2)

    def test_keys_are_needed_only_if_something_is_due(self):
        self.settle()

        def no_key():
            raise AccessError("no key")

        self.world.services = replace(
            self.world.services, bing=no_key, google=no_key, mailer=None
        )
        self.assertEqual(self.run_job(), [])

    def test_changed_sitemap_alone_is_submitted(self):
        self.settle()
        with Store.open(self.path) as store:
            for engine in (Engine.BING, Engine.GOOGLE):
                store.save_submitted_sitemap(engine, "another one")
        self.assertEqual(self.run_job(), [])
        self.assertEqual((self.world.bing.sitemaps, self.world.google.sitemaps), (2, 2))
        self.assertEqual(self.world.bing.urls, [])

    def test_refusal_of_all_queries_is_a_fault_and_ends_them(self):
        self.world.google.failures[url("/a")] = AccessError("quota exceeded")
        self.world.google.failures[url("/b")] = AccessError("quota exceeded")
        report = self.attempt(HOUR)
        self.assertEqual(report.faults, ["Google: quota exceeded"])
        self.assertEqual(report.page_problems, {})
        self.assertEqual(len(self.world.google.inspected), 1)

    def test_refused_sitemap_does_not_lose_submitted_urls(self):
        self.settle()
        self.world.site.publish("/a", NOON + 7 * HOUR)
        self.world.bing.sitemap_failure = EngineError("SubmitFeed")
        self.assertEqual(self.run_job(), ["Bing: SubmitFeed"])
        self.world.bing.sitemap_failure = None
        self.assertEqual(self.run_job(), [])
        self.assertEqual(self.world.bing.urls, [[url("/a")]])
        self.assertEqual(self.world.bing.sitemaps, 2)

    def test_one_refused_page_does_not_block_google(self):
        self.world.google.failures[url("/a")] = EngineError("HTTP 500")
        self.world.google.crawls[url("/b")] = NOON
        self.assertEqual(self.run_job(), ["page /a: Google: HTTP 500"])
        self.assertEqual(self.open_urls(Engine.GOOGLE), ["/a"])

    def test_google_is_left_alone_after_three_failures(self):
        for number in range(5):
            self.world.site.publish(f"/{number}", NOON)
        for loc in self.world.site.locs:
            self.world.google.failures[loc] = EngineError("HTTP 500")
        self.assertEqual(len(self.run_job()), 4)
        self.assertEqual(len(self.world.google.inspected), 3)

    def test_failing_pages_do_not_keep_the_others_from_their_turn(self):
        for number in range(5):
            self.world.site.publish(f"/{number}", NOON)
        for path in ("/0", "/1", "/2"):
            self.world.google.failures[url(path)] = EngineError("HTTP 500")
        for path in ("/3", "/4", "/a", "/b"):
            self.world.google.crawls[url(path)] = NOON
        self.run_job()
        self.run_job()
        self.assertEqual(sorted(self.open_urls(Engine.GOOGLE)), ["/0", "/1", "/2"])

    def test_long_lists_are_queried_in_turns(self):
        limit = self.world.services.max_inspections
        for number in range(limit):
            self.world.site.publish(f"/{number}", NOON)
        self.run_job()
        self.run_job()
        self.assertEqual(len(self.world.google.inspected), 2 * limit)
        self.assertEqual(set(self.world.google.inspected), set(self.world.site.locs))

    def test_a_day_of_failing_runs_stays_within_the_quota_of_google(self):
        for hours in (1, 2, 3, 4, 6, 8, 12):
            attempts = 24 // hours * 3
            self.assertLessEqual(job.max_inspections(hours) * attempts, 2000)

    def test_bug_in_one_step_is_contained_and_reveals_nothing(self):
        self.settle()
        self.world.site.publish("/a", NOON + 7 * HOUR)
        self.world.bing.failure = KeyError("SECRETTEXT")
        (problem,) = self.run_job()
        self.assertRegex(
            problem, r"^Bing: unexpected error \(KeyError in fakes\.py:\d+\)$"
        )
        self.assertEqual(self.world.google.sitemaps, 2)

    def test_faults_are_kept_for_the_list_until_the_next_run(self):
        self.settle()
        self.world.site.publish("/a", NOON + 7 * HOUR)
        self.world.bing.failure = EngineError("X")
        self.run_job()
        with Store.open(self.path) as store:
            self.assertEqual(store.last_run().faults, ["Bing: X"])
        self.world.bing.failure = None
        self.run_job()
        with Store.open(self.path) as store:
            self.assertEqual(store.last_run().faults, [])
            self.assertEqual(store.last_run().finished_at, self.world.time)

    # --- attempts

    def test_passing_failure_is_repeated_within_the_run(self):
        self.settle()
        self.world.site.publish("/a", NOON + 7 * HOUR)
        self.world.bing.failure = EngineError("X")
        pauses = []

        def sleep(seconds):
            pauses.append(seconds)
            self.world.bing.failure = None

        self.assertEqual(job.with_retries(self.attempt, sleep).faults, [])
        self.assertEqual(pauses, [300])
        self.assertEqual(self.world.bing.urls, [[url("/a")]])

    def test_lasting_failure_ends_the_run(self):
        self.settle()
        self.world.site.publish("/a", NOON + 7 * HOUR)
        self.world.bing.failure = EngineError("X")
        pauses = []
        report = job.with_retries(self.attempt, pauses.append)
        self.assertEqual(report.faults, ["Bing: X"])
        self.assertEqual(pauses, [300, 300])

    def test_successful_run_is_not_repeated(self):
        pauses = []
        self.assertEqual(job.with_retries(self.attempt, pauses.append).faults, [])
        self.assertEqual(pauses, [])

    # --- mail

    def test_new_entries_are_announced_once(self):
        self.run_job()
        self.run_job()
        self.assertEqual(
            [subject for subject, _ in self.world.mailer.mails],
            ["New list created: 4 submissions open"],
        )

    def test_change_of_an_open_entry_is_not_announced_again(self):
        self.run_job()
        self.world.site.publish("/a", NOON + 7 * HOUR)
        self.run_job()
        self.assertEqual(len(self.world.mailer.mails), 1)

    def test_ticked_page_that_changes_is_announced_again(self):
        self.settle()
        self.world.site.publish("/a", NOON + 7 * HOUR)
        self.run_job()
        self.assertEqual(len(self.world.mailer.mails), 1)

    def test_tick_while_the_mail_is_sent(self):
        send = self.world.mailer.send

        def tick_and_send(subject, text):
            self.tick("/a")
            send(subject, text)

        self.world.mailer.send = tick_and_send
        self.run_job()
        self.world.mailer.send = send
        self.world.site.publish("/a", NOON + 7 * HOUR)
        self.run_job()
        self.assertEqual(len(self.world.mailer.mails), 2)

    def test_weekly_reminder(self):
        self.run_job()
        self.run_job(after=6 * DAY)
        self.assertEqual(len(self.world.mailer.mails), 1)
        self.run_job(after=DAY)
        self.run_job()
        self.assertEqual(len(self.world.mailer.mails), 2)
        self.assertIn("Reminder", self.world.mailer.mails[1][0])

    def test_lasting_problem_with_a_page_is_mailed_once(self):
        self.settle()
        repair = self.break_page("/a")
        subjects = []
        for step in (None, None, None, repair, lambda: self.break_page("/a"), None):
            if step:
                step()
            self.world.mailer.mails.clear()
            self.run_job()
            subjects.append([subject for subject, _ in self.world.mailer.mails])
        mail = ["1 page with problems"]
        self.assertEqual(subjects, [[], mail, [], [], [], mail])

    def test_problem_that_passes_is_not_mailed(self):
        self.settle()
        repair = self.break_page("/a")
        self.run_job()
        repair()
        self.run_job()
        self.assertEqual(self.world.mailer.mails, [])

    def test_unsolved_problem_is_part_of_the_weekly_reminder(self):
        self.settle()
        self.break_page("/a")
        self.run_job()
        self.run_job()
        self.run_job(after=7 * DAY)
        self.assertEqual(
            [subject for subject, _ in self.world.mailer.mails],
            ["1 page with problems", "Reminder: 1 page with problems"],
        )

    def test_failed_mail_is_sent_by_the_next_run(self):
        self.world.mailer.failure = MailError("sending failed")
        self.assertEqual(self.run_job(), ["Mail: sending failed"])
        self.world.mailer.failure = None
        self.assertEqual(self.run_job(), [])
        self.assertEqual(len(self.world.mailer.mails), 1)

    # --- dry run

    def test_comparison_alone_stores_nothing(self):
        self.settle()
        before = self.snapshot()
        with Store.open(self.path) as store:
            last = store.last_reading()
        self.world.site.publish("/a", NOON + 7 * HOUR)
        update = job.update_pages(before[0], last, self.world.services)
        self.assertNotEqual(update.pages, before[0])
        self.assertEqual(self.snapshot(), before)


if __name__ == "__main__":
    unittest.main()
