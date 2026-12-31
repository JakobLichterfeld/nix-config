"""Command line: run, dry-run and serve."""

import argparse
import json
import os
import sqlite3
import sys
import time
from dataclasses import dataclass
from pathlib import Path
from zoneinfo import ZoneInfo

from . import job, model
from .engines import Bing, Google, read_secret, service_account_token
from .fetch import Fetcher
from .mailer import Mailer
from .model import Engine, Report, page_path
from .site import Site, SitemapError
from .store import StateMissing, StateUnusable, Store
from .web import WebConfig, create_app, make_server

# File names below $CREDENTIALS_DIRECTORY, set by the LoadCredential of the unit
BING_KEY = "bing-api-key"
GOOGLE_ACCOUNT = "google-service-account"

DEFAULT_CONFIG = Path("/etc/search-submission.json")


@dataclass(frozen=True)
class Config:
    site_url: str
    state_dir: str
    list_url: str
    listen_address: str
    listen_port: int
    interval_hours: int
    overdue_after_seconds: int
    timezone: str
    mail_sender_name: str
    mail_sender: str
    mail_recipient: str

    @classmethod
    def load(cls, path: Path) -> "Config":
        return cls(**json.loads(path.read_text()))

    @property
    def state(self) -> Path:
        return Path(self.state_dir) / "state.sqlite"


def now() -> int:
    return time.time_ns() // 1_000_000


def build_services(config: Config) -> job.Services:
    fetcher = Fetcher()
    credentials = Path(os.environ.get("CREDENTIALS_DIRECTORY", "/nonexistent"))
    return job.Services(
        site=Site(fetcher, config.site_url, now),
        bing=lambda: Bing(
            fetcher, config.site_url, read_secret(credentials / BING_KEY, "API key")
        ),
        google=lambda: Google(
            fetcher,
            config.site_url,
            service_account_token(fetcher.session, credentials / GOOGLE_ACCOUNT),
        ),
        mailer=Mailer(
            config.mail_sender_name, config.mail_sender, config.mail_recipient
        ),
        now=now,
        list_url=config.list_url,
        max_inspections=job.max_inspections(config.interval_hours),
    )


def print_report(report: Report) -> None:
    for fault in report.faults:
        print(fault, file=sys.stderr)
    for url, text in report.page_problems.items():
        print(f"page {page_path(url)}: {text}", file=sys.stderr)


def run(config: Config) -> int:
    services = build_services(config)

    def attempt() -> Report:
        with Store.open(config.state, create=True) as store:
            if store.last_reading() is None:
                print("No stored pages yet, creating the list.", flush=True)
            report = job.run(store, services)
        print_report(report)
        return report

    report = job.with_retries(attempt, time.sleep)
    print(
        f"Run finished, faults: {len(report.faults)},"
        f" pages with problems: {len(report.page_problems)}"
    )
    return 1 if report.faults else 0


def dry_run(config: Config) -> int:
    """Shows what is due. Submits nothing and opens the state read-only."""
    try:
        with Store.open(config.state, read_only=True) as store:
            known, last = store.pages(), store.last_reading()
            done = {engine: store.done(engine) for engine in Engine}
    except StateMissing:
        print("No state yet, the first run creates it.")
        known, last, done = [], None, {engine: {} for engine in Engine}
    services = build_services(config)
    try:
        update = job.update_pages(known, last, services)
    except SitemapError as error:
        print(error, file=sys.stderr)
        return 1
    for engine in update.settled:
        done[engine] = {page.url: page.revision for page in update.pages}
    for engine in Engine:
        due = model.open_pages(update.pages, done[engine])
        print(f"\n{engine.capitalize()}: {len(due)} due")
        for page in due:
            print(f"  {'removed' if page.removed else 'current'}  {page.url}")
    print(
        "\nThe job drops the Google entries that were crawled since their last change."
    )
    print_report(update.report)
    return 1 if update.report.faults else 0


def serve(config: Config) -> int:
    web = WebConfig(
        state=config.state,
        origin=config.list_url.rstrip("/"),
        interval_hours=config.interval_hours,
        overdue_after_seconds=config.overdue_after_seconds,
        timezone=ZoneInfo(config.timezone),
        now=now,
    )
    make_server(create_app(web), config.listen_address, config.listen_port).run()
    return 0


COMMANDS = {"run": run, "dry-run": dry_run, "serve": serve}


def main() -> int:
    parser = argparse.ArgumentParser(prog="search-submission")
    parser.add_argument("--config", type=Path, default=DEFAULT_CONFIG)
    parser.add_argument("command", choices=COMMANDS)
    arguments = parser.parse_args()
    try:
        return COMMANDS[arguments.command](Config.load(arguments.config))
    except (StateUnusable, sqlite3.Error) as error:
        print(f"state not usable: {error}", file=sys.stderr)
        return 1


if __name__ == "__main__":
    sys.exit(main())
