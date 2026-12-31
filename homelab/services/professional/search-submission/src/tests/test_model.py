import unittest

from search_submission import model
from search_submission.model import (
    SITE,
    Engine,
    Inspection,
    Mail,
    Observation,
    Page,
    PageProblem,
)

from .fakes import DAY, NOON


def seen(updated_on=100, url="u", loc="l"):
    return Observation(url=url, loc=loc, title="T", updated_on=updated_on)


def page(url="u", revision=100, removed=False, loc="l"):
    return Page(url, loc, "T", revision, removed, revision)


def inspection(last_crawl, fetched=True):
    return Inspection(last_crawl, fetched, "", None)


class Revisions(unittest.TestCase):
    def test_new_page_starts_with_its_change_date(self):
        self.assertEqual(model.observe(None, seen(100), NOON).revision, 100)

    def test_page_written_long_before_it_appeared(self):
        self.assertEqual(model.observe(None, seen(100), NOON, 300).revision, 300)
        self.assertEqual(model.observe(None, seen(400), NOON, 300).revision, 400)

    def test_unchanged_page_keeps_its_revision(self):
        first = model.observe(None, seen(100), NOON)
        self.assertEqual(model.observe(first, seen(100), NOON + 1), first)

    def test_second_change_on_the_same_day_is_a_new_revision(self):
        first = model.observe(None, seen(NOON), NOON)
        self.assertEqual(
            model.observe(first, seen(NOON + 1), NOON + 2).revision, NOON + 1
        )

    def test_restored_older_version_is_a_new_revision(self):
        first = model.observe(None, seen(100), NOON)
        restored = model.observe(first, seen(50), NOON)
        self.assertEqual(restored.revision, NOON)
        self.assertEqual(model.observe(restored, seen(50), NOON + 1).revision, NOON)

    def test_change_after_a_restore_never_lowers_the_revision(self):
        restored = model.observe(page(revision=100), seen(50), NOON)
        changed = model.observe(restored, seen(60), NOON - 5)
        self.assertGreater(changed.revision, restored.revision)

    def test_change_date_that_equals_the_revision_is_still_a_change(self):
        restored = model.observe(page(revision=100), seen(50), NOON)
        self.assertEqual(restored.revision, NOON)
        changed = model.observe(restored, seen(NOON), NOON + 5)
        self.assertEqual(changed.revision, NOON + 5)

    def test_removed_page_that_returns_with_a_newer_version(self):
        removed = model.remove(page(revision=100), 300)
        returned = model.observe(removed, seen(350), 400)
        self.assertEqual((returned.removed, returned.revision), (False, 400))

    def test_removed_page_that_returns_unchanged_is_a_new_revision(self):
        removed = model.remove(model.observe(None, seen(100), 200), 300)
        self.assertEqual((removed.removed, removed.revision), (True, 300))
        returned = model.observe(removed, seen(100), 400)
        self.assertEqual((returned.removed, returned.revision), (False, 400))

    def test_removal_is_recorded_once(self):
        removed = model.remove(page(), 300)
        self.assertEqual(model.remove(removed, 400), removed)

    def test_clock_running_behind_still_raises_the_revision(self):
        self.assertEqual(model.remove(page(revision=500), 300).revision, 501)


class Due(unittest.TestCase):
    def test_open_until_the_current_revision_is_done(self):
        self.assertTrue(model.is_open(page(revision=100), None))
        self.assertTrue(model.is_open(page(revision=100), 99))
        self.assertFalse(model.is_open(page(revision=100), 100))

    def test_longest_waiting_first(self):
        pages = [page("b", 300), page("a", 200), page("c", 100)]
        due = model.open_pages(pages, {"c": 100})
        self.assertEqual([entry.url for entry in due], ["a", "b"])

    def test_entries_with_the_same_canonical_count_once(self):
        merged = model.merge_observations([seen(1, "u", "a"), seen(2, "u", "b")])
        self.assertEqual(merged, {"u": seen(2, "u", "b")})


class Removal(unittest.TestCase):
    def test_only_pages_missing_from_a_complete_reading_are_candidates(self):
        known = [
            page("kept"),
            page("gone", loc="x"),
            page("unread", loc="y"),
            page("already", removed=True),
        ]
        missing = model.vanished(known, ["kept"], ["y"])
        self.assertEqual([entry.url for entry in missing], ["gone"])

    def test_proof_of_removal(self):
        for status in (301, 308, 404, 410):
            self.assertTrue(model.is_gone(status, False), status)
        for status in (200, 302, 307, 401, 403, 429, 500, 503):
            self.assertFalse(model.is_gone(status, False), status)
        self.assertTrue(model.is_gone(200, True))
        self.assertFalse(model.is_gone(500, True), "an error page says nothing")


class GoogleHas(unittest.TestCase):
    def test_crawl_since_the_change(self):
        self.assertTrue(model.google_has(page(revision=100), inspection(100)))
        self.assertFalse(model.google_has(page(revision=100), inspection(99)))

    def test_never_crawled(self):
        self.assertFalse(model.google_has(page(), inspection(None)))
        self.assertTrue(model.google_has(page(removed=True), inspection(None)))

    def test_failed_crawl_counts_only_for_a_removed_page(self):
        failed = inspection(200, fetched=False)
        self.assertFalse(model.google_has(page(), failed))
        self.assertTrue(model.google_has(page(removed=True), failed))


class Sitemap(unittest.TestCase):
    def test_fingerprint_follows_pages_changes_and_removals(self):
        before = model.sitemap_fingerprint([page("a"), page("b")])
        self.assertEqual(before, model.sitemap_fingerprint([page("b"), page("a")]))
        self.assertNotEqual(
            before, model.sitemap_fingerprint([page("a"), page("b", 101)])
        )
        only_a = model.sitemap_fingerprint([page("a")])
        self.assertNotEqual(before, only_a)
        self.assertEqual(
            only_a, model.sitemap_fingerprint([page("a"), page("b", removed=True)])
        )


class Reports(unittest.TestCase):
    def test_two_problems_with_one_page(self):
        report = model.Report()
        report.add_page_problem("u", "X")
        report.add_page_problem("u", "Y")
        self.assertEqual(report.page_problems, {"u": "X; Y"})

    def test_half_of_the_pages_are_still_single_ones(self):
        failures = {"https://example.com/a": "X"}
        for total, is_fault in ((1, True), (2, False)):
            report = model.Report()
            report.add_failures(failures, total)
            self.assertEqual(bool(report.faults), is_fault)
            self.assertEqual(report.page_problems, {} if is_fault else failures)
            self.assertEqual(report.unchecked, set(failures) if is_fault else set())
        report = model.Report()
        report.add_failures({}, 0)
        self.assertEqual(report, model.Report())

    def test_path(self):
        for url, path in (
            ("https://example.com", "/"),
            ("https://example.com/", "/"),
            ("https://example.com/a?b=c", "/a?b=c"),
        ):
            self.assertEqual(model.page_path(url), path)


class Lasting(unittest.TestCase):
    def test_only_what_is_still_there_after_half_an_hour(self):
        def noticed(minutes_ago):
            since = NOON - minutes_ago * 60_000
            return PageProblem(SITE, "u", "X", since, False)

        problems = [noticed(29), noticed(30), noticed(31)]
        self.assertEqual(model.lasting(problems, NOON), problems[1:])


class MailDue(unittest.TestCase):
    ENTRY = (Engine.BRAVE, "u")

    def test_nothing_open(self):
        self.assertIsNone(model.mail_due([], [self.ENTRY], None, NOON))

    def test_first_mail_of_a_state(self):
        due = [self.ENTRY]
        for announced in ([], due):
            self.assertIs(model.mail_due(due, announced, None, NOON), Mail.FIRST)

    def test_new_entry(self):
        self.assertIs(model.mail_due([self.ENTRY], [], NOON, NOON), Mail.NEW)

    def test_known_entry_is_repeated_weekly(self):
        due = [self.ENTRY]
        self.assertIsNone(model.mail_due(due, due, NOON, NOON + 7 * DAY - 1))
        self.assertIs(model.mail_due(due, due, NOON, NOON + 7 * DAY), Mail.REMINDER)

    def test_same_page_at_another_engine_is_a_new_entry(self):
        due = [self.ENTRY, (Engine.GOOGLE, "u")]
        self.assertIs(model.mail_due(due, [self.ENTRY], NOON, NOON), Mail.NEW)


if __name__ == "__main__":
    unittest.main()
