"""The submission state: the known pages and what each search engine already has.

One SQLite file, written by the job and by the web list. Every change is one transaction, so
neither a crash nor the other writer leaves half a state behind.
"""

import json
import sqlite3
from collections.abc import Collection, Iterable, Iterator, Mapping
from contextlib import contextmanager
from dataclasses import dataclass
from pathlib import Path

from .model import SITE, Engine, Inspection, LastReading, Page, PageProblem

SCHEMA_VERSION = 1

SCHEMA = (
    """
    CREATE TABLE pages (
        url TEXT PRIMARY KEY,
        loc TEXT NOT NULL,
        title TEXT NOT NULL,
        updated_on INTEGER NOT NULL,
        removed INTEGER NOT NULL CHECK (removed IN (0, 1)),
        revision INTEGER NOT NULL
    ) STRICT
    """,
    """
    CREATE TABLE done (
        engine TEXT NOT NULL,
        url TEXT NOT NULL REFERENCES pages (url),
        revision INTEGER NOT NULL,
        done_at INTEGER NOT NULL,
        by_hand INTEGER NOT NULL CHECK (by_hand IN (0, 1)),
        PRIMARY KEY (engine, url)
    ) STRICT
    """,
    # open entries the person has been told about
    """
    CREATE TABLE announced (
        engine TEXT NOT NULL,
        url TEXT NOT NULL REFERENCES pages (url),
        PRIMARY KEY (engine, url)
    ) STRICT
    """,
    # last answer of Google per page, only for display and for the order of the next queries;
    # coverage is NULL as long as Google never gave an answer
    """
    CREATE TABLE inspections (
        url TEXT PRIMARY KEY REFERENCES pages (url),
        asked_at INTEGER NOT NULL,
        last_crawl INTEGER,
        coverage TEXT,
        link TEXT
    ) STRICT
    """,
    # unsolved problems with single pages, of the site or an engine; the page need not be known
    """
    CREATE TABLE page_problems (
        source TEXT NOT NULL,
        url TEXT NOT NULL,
        text TEXT NOT NULL,
        since INTEGER NOT NULL,
        announced INTEGER NOT NULL DEFAULT 0 CHECK (announced IN (0, 1)),
        PRIMARY KEY (source, url)
    ) STRICT
    """,
    "CREATE TABLE meta (key TEXT PRIMARY KEY, value TEXT NOT NULL) STRICT",
)


class StateMissing(Exception):
    """There is no state yet. Only the job creates one."""


class StateUnusable(Exception):
    """The state was written by another version of this program."""


@dataclass(frozen=True)
class DoneEntry:
    engine: Engine
    page: Page
    done_at: int


@dataclass(frozen=True)
class CheckedInspection:
    asked_at: int
    last_crawl: int | None
    coverage: str | None  # None if Google never gave an answer
    link: str | None


@dataclass(frozen=True)
class LastRun:
    finished_at: int
    faults: list[str]


def _connect(path: Path, mode: str) -> sqlite3.Connection:
    # isolation_level None: transactions are explicit, see `_transaction`
    db = sqlite3.connect(
        f"{path.absolute().as_uri()}?mode={mode}",
        uri=True,
        timeout=15,
        isolation_level=None,
    )
    db.execute("PRAGMA foreign_keys = ON")
    return db


def _is_missing(path: Path) -> bool:
    """Whether there is certainly no file. One that may not be looked at is not missing."""
    try:
        path.stat()
    except FileNotFoundError:
        return True
    except OSError:
        return False
    return False


def _page(row: tuple) -> Page:
    url, loc, title, updated_on, removed, revision = row
    return Page(url, loc, title, updated_on, bool(removed), revision)


class Store:
    def __init__(self, db: sqlite3.Connection):
        self._db = db

    @classmethod
    @contextmanager
    def open(
        cls, path: Path, *, create: bool = False, read_only: bool = False
    ) -> Iterator["Store"]:
        """Opens the state. With `create` a missing one is created, without any page."""
        mode = "ro" if read_only else "rwc" if create else "rw"
        try:
            db = _connect(path, mode)
        except sqlite3.OperationalError:
            if not create and _is_missing(path):
                raise StateMissing from None
            raise
        try:
            if create:
                cls(db)._create_schema()
            version = db.execute("PRAGMA user_version").fetchone()[0]
            if version == 0:
                raise StateMissing
            if version != SCHEMA_VERSION:
                raise StateUnusable(f"schema {version}, expected {SCHEMA_VERSION}")
            yield cls(db)
        finally:
            db.close()

    def _create_schema(self) -> None:
        with self._transaction():
            if self._db.execute("PRAGMA user_version").fetchone()[0] != 0:
                return
            for statement in SCHEMA:
                self._db.execute(statement)
            # Set in the same transaction: a file without it holds no state.
            self._db.execute(f"PRAGMA user_version = {SCHEMA_VERSION}")

    @contextmanager
    def _transaction(self) -> Iterator[None]:
        # IMMEDIATE takes the write lock up front: what is read inside stays true until commit
        self._db.execute("BEGIN IMMEDIATE")
        try:
            yield
            self._db.execute("COMMIT")
        except BaseException:
            # A failed COMMIT can leave the transaction open, which would block the next one.
            if self._db.in_transaction:
                self._db.execute("ROLLBACK")
            raise

    # --- pages

    def pages(self) -> list[Page]:
        return [
            _page(row)
            for row in self._db.execute(
                "SELECT url, loc, title, updated_on, removed, revision FROM pages ORDER BY url"
            )
        ]

    def last_reading(self) -> LastReading | None:
        """The last reading of the site, None if there was none yet."""
        value = self._meta("last_reading")
        return None if value is None else LastReading(**json.loads(value))

    def save_reading(
        self,
        pages: list[Page],
        reading: LastReading,
        settled: Iterable[Engine] = (),
    ) -> None:
        """Stores what a reading of the site found. The engines in `settled` have it all."""
        value = json.dumps(
            {"at": reading.at, "unread": dict(reading.unread)}, ensure_ascii=False
        )
        with self._transaction():
            self._save_meta("last_reading", value)
            self._save_pages(pages)
            for engine in settled:
                for page in pages:
                    self._save_done(
                        engine, page.url, page.revision, reading.at, by_hand=False
                    )

    def _save_pages(self, pages: list[Page]) -> None:
        self._db.executemany(
            """
            INSERT INTO pages (url, loc, title, updated_on, removed, revision)
            VALUES (?, ?, ?, ?, ?, ?)
            ON CONFLICT (url) DO UPDATE SET
                loc = excluded.loc, title = excluded.title, updated_on = excluded.updated_on,
                removed = excluded.removed, revision = excluded.revision
            """,
            [
                (p.url, p.loc, p.title, p.updated_on, int(p.removed), p.revision)
                for p in pages
            ],
        )

    # --- done

    def done(self, engine: Engine) -> dict[str, int]:
        """The last version the engine has, per URL."""
        return dict(
            self._db.execute(
                "SELECT url, revision FROM done WHERE engine = ?", (engine,)
            )
        )

    def mark_done(self, engine: Engine, page: Page, now: int) -> None:
        """Records what the job got confirmed for exactly this version of the page."""
        with self._transaction():
            self._save_done(engine, page.url, page.revision, now, by_hand=False)

    def tick(self, engine: Engine, url: str, revision: int, now: int) -> bool:
        """Closes an entry by hand. False if the page has changed since it was shown."""
        with self._transaction():
            if not self._is_current(url, revision):
                return False
            self._save_done(engine, url, revision, now, by_hand=True)
            return True

    def untick(self, engine: Engine, url: str, revision: int) -> bool:
        """Reopens an entry closed by hand. False if there is nothing to reopen."""
        with self._transaction():
            deleted = self._db.execute(
                "DELETE FROM done WHERE engine = ? AND url = ? AND revision = ? AND by_hand = 1",
                (engine, url, revision),
            ).rowcount
            if deleted:
                # The person just had it in front of them, that needs no mail.
                self._announce([(engine, url)])
            return bool(deleted)

    def recently_ticked(self, limit: int) -> list[DoneEntry]:
        """The entries last closed by hand whose page has not changed since."""
        return [
            DoneEntry(Engine(engine), _page(tuple(row)), done_at)
            for engine, done_at, *row in self._db.execute(
                """
                SELECT done.engine, done.done_at, pages.url, pages.loc, pages.title,
                       pages.updated_on, pages.removed, pages.revision
                FROM done JOIN pages ON pages.url = done.url AND pages.revision = done.revision
                WHERE done.by_hand = 1
                ORDER BY done.done_at DESC, done.url
                LIMIT ?
                """,
                (limit,),
            )
        ]

    def _is_current(self, url: str, revision: int) -> bool:
        row = self._db.execute(
            "SELECT revision FROM pages WHERE url = ?", (url,)
        ).fetchone()
        return row is not None and row[0] == revision

    def _save_done(
        self, engine: Engine, url: str, revision: int, now: int, *, by_hand: bool
    ) -> None:
        # Never replaces a newer version, and keeps who closed the entry first.
        self._db.execute(
            """
            INSERT INTO done (engine, url, revision, done_at, by_hand) VALUES (?, ?, ?, ?, ?)
            ON CONFLICT (engine, url) DO UPDATE SET
                revision = excluded.revision, done_at = excluded.done_at,
                by_hand = excluded.by_hand
            WHERE excluded.revision > done.revision
            """,
            (engine, url, revision, now, int(by_hand)),
        )
        # Closed, so the next version is a new entry that has to be announced again.
        self._db.execute(
            "DELETE FROM announced WHERE engine = ? AND url = ?", (engine, url)
        )
        self._end_problem(engine, url)

    # --- sitemap

    def submitted_sitemap(self, engine: Engine) -> str | None:
        return self._meta(f"sitemap:{engine}")

    def save_submitted_sitemap(self, engine: Engine, fingerprint: str) -> None:
        with self._transaction():
            self._save_meta(f"sitemap:{engine}", fingerprint)

    # --- Google

    def inspections(self) -> dict[str, CheckedInspection]:
        return {
            url: CheckedInspection(asked_at, last_crawl, coverage, link)
            for url, asked_at, last_crawl, coverage, link in self._db.execute(
                "SELECT url, asked_at, last_crawl, coverage, link FROM inspections"
            )
        }

    def save_inspection(self, url: str, inspection: Inspection, now: int) -> None:
        with self._transaction():
            self._end_problem(Engine.GOOGLE, url)
            self._db.execute(
                """
                INSERT INTO inspections (url, asked_at, last_crawl, coverage, link)
                VALUES (?, ?, ?, ?, ?)
                ON CONFLICT (url) DO UPDATE SET
                    asked_at = excluded.asked_at, last_crawl = excluded.last_crawl,
                    coverage = excluded.coverage, link = excluded.link
                """,
                (url, now, inspection.last_crawl, inspection.coverage, inspection.link),
            )

    def save_failed_inspection(self, url: str, problem: str, now: int) -> None:
        """Keeps the last answer. The time moves the page to the end of the next queries."""
        with self._transaction():
            self._save_problem(Engine.GOOGLE, url, problem, now)
            self._db.execute(
                """
                INSERT INTO inspections (url, asked_at) VALUES (?, ?)
                ON CONFLICT (url) DO UPDATE SET asked_at = excluded.asked_at
                """,
                (url, now),
            )

    # --- problems with single pages

    def page_problems(self) -> list[PageProblem]:
        """Longest known first."""
        return [
            PageProblem(source, url, text, since, bool(announced))
            for source, url, text, since, announced in self._db.execute(
                """
                SELECT source, url, text, since, announced FROM page_problems
                ORDER BY since, url, source
                """
            )
        ]

    def save_site_problems(
        self, problems: Mapping[str, str], unchecked: Collection[str], now: int
    ) -> None:
        """Stores what a reading of the site found. Any other problem of the site is solved,
        except for the pages it could not check."""
        with self._transaction():
            for known in self.page_problems():
                if known.url not in problems and known.url not in unchecked:
                    self._end_problem(SITE, known.url)
            for url, text in problems.items():
                self._save_problem(SITE, url, text, now)

    def _save_problem(self, source: str, url: str, text: str, now: int) -> None:
        # One that is already known keeps its time and its mail.
        self._db.execute(
            """
            INSERT INTO page_problems (source, url, text, since) VALUES (?, ?, ?, ?)
            ON CONFLICT (source, url) DO UPDATE SET text = excluded.text
            """,
            (source, url, text, now),
        )

    def _end_problem(self, source: str, url: str) -> None:
        self._db.execute(
            "DELETE FROM page_problems WHERE source = ? AND url = ?", (source, url)
        )

    # --- mail

    def announced(self) -> set[tuple[Engine, str]]:
        return {
            (Engine(engine), url)
            for engine, url in self._db.execute("SELECT engine, url FROM announced")
        }

    def last_mail(self) -> int | None:
        value = self._meta("last_mail")
        return None if value is None else int(value)

    def save_mail(
        self,
        entries: Iterable[tuple[Engine, str]],
        problems: Iterable[PageProblem],
        now: int,
    ) -> None:
        """Records a sent mail about these open entries and these problems."""
        with self._transaction():
            self._announce(entries)
            self._db.executemany(
                "UPDATE page_problems SET announced = 1 WHERE source = ? AND url = ?",
                [(problem.source, problem.url) for problem in problems],
            )
            self._save_meta("last_mail", str(now))

    def _announce(self, entries: Iterable[tuple[Engine, str]]) -> None:
        # Only what is still open: an entry ticked off while the mail was on its way would
        # otherwise count as announced, and its next version would go unmentioned.
        self._db.executemany(
            """
            INSERT INTO announced (engine, url)
            SELECT :engine, url FROM pages
            WHERE url = :url AND NOT EXISTS (
                SELECT 1 FROM done
                WHERE done.engine = :engine AND done.url = pages.url
                    AND done.revision >= pages.revision
            )
            ON CONFLICT DO NOTHING
            """,
            [{"engine": engine, "url": url} for engine, url in entries],
        )

    # --- runs

    def last_run(self) -> LastRun | None:
        value = self._meta("last_run")
        if value is None:
            return None
        return LastRun(**json.loads(value))

    def save_run(self, faults: list[str], now: int) -> None:
        with self._transaction():
            value = json.dumps(
                {"finished_at": now, "faults": faults}, ensure_ascii=False
            )
            self._save_meta("last_run", value)

    def _meta(self, key: str) -> str | None:
        row = self._db.execute(
            "SELECT value FROM meta WHERE key = ?", (key,)
        ).fetchone()
        return None if row is None else row[0]

    def _save_meta(self, key: str, value: str) -> None:
        self._db.execute(
            """
            INSERT INTO meta (key, value) VALUES (?, ?)
            ON CONFLICT (key) DO UPDATE SET value = excluded.value
            """,
            (key, value),
        )
