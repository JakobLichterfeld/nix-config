import sqlite3
import tempfile
import unittest
from pathlib import Path
from unittest import mock

from search_submission import store as store_module
from search_submission.model import (
    SITE,
    Engine,
    Inspection,
    LastReading,
    Page,
    PageProblem,
)
from search_submission.store import StateMissing, StateUnusable, Store

URL = "https://example.com/a"


def at(moment, unread=None):
    return LastReading(moment, unread or {})


def page(revision=100, url=URL, removed=False):
    return Page(url, url, "Title", revision, removed, revision)


class StoreTest(unittest.TestCase):
    def setUp(self):
        directory = tempfile.TemporaryDirectory()
        self.addCleanup(directory.cleanup)
        # a space and a question mark must not end up as part of the SQLite URI
        self.path = Path(directory.name) / "a state?.sqlite"

    def create(self, pages):
        with Store.open(self.path, create=True) as store:
            store.save_reading(pages, at(1), [Engine.BING])

    def test_only_the_job_creates_a_missing_state(self):
        for read_only in (True, False):
            with (
                self.assertRaises(StateMissing),
                Store.open(self.path, read_only=read_only),
            ):
                pass
            self.assertFalse(self.path.exists())

    def test_state_that_cannot_be_opened_is_not_missing(self):
        self.create([page()])
        self.path.chmod(0)
        with self.assertRaises(sqlite3.OperationalError), Store.open(self.path):
            pass
        nowhere = self.path.parent / "missing" / "state.sqlite"
        with (
            self.assertRaises(sqlite3.OperationalError),
            Store.open(nowhere, create=True),
        ):
            pass

    def test_state_in_a_locked_directory_is_not_missing(self):
        folder = self.path.parent / "locked"
        folder.mkdir()
        self.addCleanup(folder.chmod, 0o700)
        for exists in (False, True):
            if exists:
                with Store.open(folder / "state.sqlite", create=True):
                    pass
            folder.chmod(0)
            with (
                self.subTest(exists=exists),
                self.assertRaises(sqlite3.OperationalError),
                Store.open(folder / "state.sqlite", read_only=True),
            ):
                pass
            folder.chmod(0o700)

    def test_state_is_closed_afterwards(self):
        self.create([page()])
        with Store.open(self.path) as store:
            pass
        with self.assertRaises(sqlite3.ProgrammingError):
            store.pages()

    def test_empty_file_counts_as_missing(self):
        self.path.touch()
        with self.assertRaises(StateMissing), Store.open(self.path):
            pass
        self.create([page()])
        with Store.open(self.path) as store:
            self.assertEqual(store.pages(), [page()])

    def test_new_state_is_empty(self):
        with Store.open(self.path, create=True) as store:
            self.assertEqual(store.pages(), [])
            self.assertIsNone(store.last_reading())
            self.assertIsNone(store.last_run())

    def test_existing_state_is_kept(self):
        self.create([page()])
        with Store.open(self.path, create=True) as store:
            self.assertEqual(store.pages(), [page()])
            self.assertEqual(store.last_reading(), at(1))

    def test_two_creators_at_once(self):
        with (
            Store.open(self.path, create=True) as first,
            Store.open(self.path, create=True) as second,
        ):
            first.save_reading([page()], at(1))
            self.assertEqual(second.pages(), [page()])

    def test_failed_creation_leaves_no_state(self):
        broken = store_module.SCHEMA + ("CREATE NONSENSE",)
        with (
            mock.patch.object(store_module, "SCHEMA", broken),
            self.assertRaises(sqlite3.OperationalError),
            Store.open(self.path, create=True),
        ):
            pass
        with self.assertRaises(StateMissing), Store.open(self.path):
            pass
        self.create([page()])

    def test_damaged_state_is_not_replaced(self):
        content = b"not a database, but long enough to look at" * 50
        self.path.write_bytes(content)
        with (
            self.assertRaises(sqlite3.DatabaseError),
            Store.open(self.path, create=True),
        ):
            pass
        self.assertEqual(self.path.read_bytes(), content)

    def test_last_reading(self):
        self.create([page()])
        with Store.open(self.path) as store:
            store.save_reading([page()], at(5, {URL: 3}))
            self.assertEqual(store.last_reading(), at(5, {URL: 3}))

    def test_unknown_schema_is_refused(self):
        self.create([])
        db = sqlite3.connect(self.path)
        db.execute("PRAGMA user_version = 99")
        db.close()
        for create in (True, False):
            with (
                self.assertRaises(StateUnusable),
                Store.open(self.path, create=create),
            ):
                pass

    def test_read_only_state_cannot_be_changed(self):
        self.create([page()])
        with (
            Store.open(self.path, read_only=True) as store,
            self.assertRaises(sqlite3.OperationalError),
        ):
            store.save_reading([page(200)], at(5))

    def test_engines_are_separate(self):
        self.create([page()])
        with Store.open(self.path) as store:
            self.assertEqual(store.done(Engine.BING), {URL: 100})
            self.assertEqual(store.done(Engine.BRAVE), {})

    def test_failed_transaction_changes_nothing(self):
        self.create([page()])
        with Store.open(self.path) as store:
            with self.assertRaises(sqlite3.IntegrityError):
                store.save_reading([page(200), page(300, url=None)], at(5))
            self.assertEqual((store.pages(), store.last_reading()), ([page()], at(1)))

    def test_failed_commit_does_not_block_the_next_change(self):
        self.create([page()])
        with Store.open(self.path) as store:
            store._db.execute("PRAGMA busy_timeout = 0")
            reader = sqlite3.connect(self.path, isolation_level=None)
            self.addCleanup(reader.close)
            reader.execute("BEGIN")
            reader.execute("SELECT url FROM pages").fetchall()
            with self.assertRaises(sqlite3.OperationalError):
                store.save_run([], 5)  # a reader blocks the commit
            reader.execute("COMMIT")
            store.save_run([], 6)
            self.assertEqual(store.last_run().finished_at, 6)

    def test_mail_does_not_announce_what_was_ticked_meanwhile(self):
        self.create([page()])
        with Store.open(self.path) as store:
            store.tick(Engine.BRAVE, URL, 100, 5)
            store.save_mail([(Engine.BRAVE, URL), (Engine.GOOGLE, URL)], [], 6)
            self.assertEqual(store.announced(), {(Engine.GOOGLE, URL)})

    def test_problems_of_the_site(self):
        self.create([])
        with Store.open(self.path) as store:
            store.save_site_problems({"b": "X", "a": "X", "d": "X"}, [], 5)
            store.save_mail([], store.page_problems()[:1], 6)
            store.save_site_problems({"a": "Y", "c": "Z"}, ["d"], 7)
            self.assertEqual(
                store.page_problems(),
                [
                    PageProblem(SITE, "a", "Y", 5, True),
                    PageProblem(SITE, "d", "X", 5, False),
                    PageProblem(SITE, "c", "Z", 7, False),
                ],
            )
            store.save_site_problems({}, [], 8)
            self.assertEqual(store.page_problems(), [])

    def test_problems_of_the_site_and_of_google_are_separate(self):
        self.create([page()])
        with Store.open(self.path) as store:
            store.save_site_problems({URL: "X"}, [], 5)
            store.save_failed_inspection(URL, "Y", 6)
            of_site, of_google = store.page_problems()
            self.assertEqual(of_google, PageProblem(Engine.GOOGLE, URL, "Y", 6, False))
            store.save_mail([], [of_google], 7)
            self.assertEqual(
                [problem.announced for problem in store.page_problems()], [False, True]
            )
            store.save_inspection(URL, Inspection(None, False, "", None), 8)
            self.assertEqual(store.page_problems(), [of_site])
            store.save_failed_inspection(URL, "Y", 9)
            store.save_site_problems({}, [], 10)
            self.assertEqual(
                store.page_problems(), [PageProblem(Engine.GOOGLE, URL, "Y", 9, False)]
            )

    def test_tick_applies_only_to_the_shown_version(self):
        self.create([page()])
        with Store.open(self.path) as store:
            store.save_reading([page(200)], at(5))
            self.assertFalse(store.tick(Engine.BRAVE, URL, 100, 5))
            self.assertFalse(store.tick(Engine.BRAVE, "unknown", 100, 5))
            self.assertEqual(store.done(Engine.BRAVE), {})
            self.assertTrue(store.tick(Engine.BRAVE, URL, 200, 5))
            self.assertEqual(store.done(Engine.BRAVE), {URL: 200})

    def test_ticking_twice_is_harmless(self):
        self.create([page()])
        with Store.open(self.path) as store:
            self.assertTrue(store.tick(Engine.BRAVE, URL, 100, 5))
            self.assertTrue(store.tick(Engine.BRAVE, URL, 100, 6))
            self.assertEqual([entry.done_at for entry in store.recently_ticked(9)], [5])

    def test_untick_reopens_without_a_new_announcement(self):
        self.create([page()])
        with Store.open(self.path) as store:
            store.tick(Engine.BRAVE, URL, 100, 5)
            self.assertTrue(store.untick(Engine.BRAVE, URL, 100))
            self.assertEqual(store.done(Engine.BRAVE), {})
            self.assertEqual(store.announced(), {(Engine.BRAVE, URL)})
            self.assertFalse(store.untick(Engine.BRAVE, URL, 100))

    def test_untick_leaves_confirmed_entries_alone(self):
        self.create([page()])
        with Store.open(self.path) as store:
            store.mark_done(Engine.GOOGLE, page(), 5)
            for engine in (Engine.BING, Engine.GOOGLE):
                self.assertFalse(store.untick(engine, URL, 100))
                self.assertEqual(store.done(engine), {URL: 100})

    def test_only_known_pages_can_be_done(self):
        self.create([page()])
        unknown = page(url="https://example.com/unknown")
        with Store.open(self.path) as store:
            with self.assertRaises(sqlite3.IntegrityError):
                store.mark_done(Engine.GOOGLE, unknown, 5)
            self.assertEqual(store.done(Engine.GOOGLE), {})

    def test_done_entry_is_announced_again_later(self):
        self.create([page()])
        with Store.open(self.path) as store:
            store.save_mail([(Engine.BRAVE, URL)], [], 5)
            store.tick(Engine.BRAVE, URL, 100, 6)
            self.assertEqual(store.announced(), set())

    def test_recently_ticked_hides_outdated_entries(self):
        self.create([page()])
        with Store.open(self.path) as store:
            store.tick(Engine.BRAVE, URL, 100, 5)
            self.assertEqual(len(store.recently_ticked(9)), 1)
            store.save_reading([page(200)], at(5))
            self.assertEqual(store.recently_ticked(9), [])


if __name__ == "__main__":
    unittest.main()
