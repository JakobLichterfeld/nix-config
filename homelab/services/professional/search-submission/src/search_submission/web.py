"""The web list and the metrics: a Flask application, served by Waitress.

Meant to run on the loopback interface behind a reverse proxy that is reachable from the
private network only. There is no login, so the pages never show anything secret, and a change
is accepted only from the list itself.
"""

import hashlib
import sqlite3
from collections.abc import Callable, Mapping
from dataclasses import dataclass
from pathlib import Path
from zoneinfo import ZoneInfo

from flask import Flask, Response, abort, redirect, render_template, request, url_for
from jinja2 import StrictUndefined
from prometheus_client import CONTENT_TYPE_LATEST, CollectorRegistry, generate_latest
from waitress.server import create_server
from werkzeug.exceptions import HTTPException

from . import model, times
from .metrics import StateCollector
from .model import Engine, Page, PageProblem
from .store import (
    CheckedInspection,
    DoneEntry,
    LastRun,
    StateMissing,
    StateUnusable,
    Store,
)

MAX_FORM_BYTES = 8192
MAX_TICKED = 10
IDLE_CONNECTION_SECONDS = 30
YEAR_SECONDS = 365 * 24 * 60 * 60

SECURITY_HEADERS = {
    "Content-Security-Policy": (
        "default-src 'none'; style-src 'self'; script-src 'self'; img-src 'self';"
        " connect-src 'self'; form-action 'self'; base-uri 'none'; frame-ancestors 'none'"
    ),
    # Not no-referrer: with it browsers send `Origin: null` along with the forms.
    "Referrer-Policy": "same-origin",
    "X-Content-Type-Options": "nosniff",
    "Cross-Origin-Opener-Policy": "same-origin",
}


@dataclass(frozen=True)
class WebConfig:
    # Opened for writing even to show it: SQLite cannot undo an interrupted change otherwise.
    state: Path
    origin: str  # scheme and host the browser uses, e.g. https://list.example.com
    interval_hours: int
    overdue_after_seconds: int
    timezone: ZoneInfo
    now: Callable[[], int]


@dataclass(frozen=True)
class Overview:
    """Everything the list shows."""

    open: Mapping[Engine, list[Page]]
    page_problems: list[PageProblem]
    inspections: Mapping[str, CheckedInspection]
    ticked: list[DoneEntry]
    last_run: LastRun | None
    now: int
    overdue_after_seconds: int
    next_run: str

    @property
    def being_created(self) -> bool:
        """Whether the very first run has not found anything yet."""
        return self.last_run is None and not any(self.open.values())

    @property
    def overdue(self) -> bool:
        if self.last_run is None:
            return False
        return self.now - self.last_run.finished_at > self.overdue_after_seconds * 1000


def read_overview(store: Store, config: WebConfig) -> Overview:
    pages, now = store.pages(), config.now()
    return Overview(
        open={engine: model.open_pages(pages, store.done(engine)) for engine in Engine},
        page_problems=store.page_problems(),
        inspections=store.inspections(),
        ticked=store.recently_ticked(MAX_TICKED),
        last_run=store.last_run(),
        now=now,
        overdue_after_seconds=config.overdue_after_seconds,
        next_run=times.next_run(now, config.interval_hours, config.timezone),
    )


def render_overview(view: Overview, notice: str | None = None) -> str:
    if view.being_created:
        return render_template("creating.html", next_run=view.next_run)
    return render_template("list.html", view=view, notice=notice)


def read_entry() -> tuple[Engine, str, int]:
    """The entry a form is about, in exactly the version that was shown."""
    engine = request.form.get("engine", type=Engine)
    url = request.form.get("url")
    revision = request.form.get("revision", type=int)
    if engine not in model.TICKABLE or url is None or revision is None:
        abort(400, "The fields are incomplete or invalid.")
    if not 0 <= revision < 2**63:  # what SQLite can store
        abort(400, "The fields are incomplete or invalid.")
    return engine, url, revision


def answer(result: str) -> Response | tuple[dict[str, str], int]:
    """JSON for app.js, for a plain form back to the list with a notice."""
    if request.accept_mimetypes.best == "application/json":
        return {"result": result}, 409 if result == "changed" else 200
    return redirect(url_for("index", notice=result), 303)


def create_app(config: WebConfig) -> Flask:
    app = Flask(__name__)
    app.config["SEND_FILE_MAX_AGE_DEFAULT"] = YEAR_SECONDS
    app.jinja_env.trim_blocks = app.jinja_env.lstrip_blocks = True
    app.jinja_env.undefined = (
        StrictUndefined  # a misspelled name fails instead of showing nothing
    )
    app.add_template_filter(times.ago)
    app.add_template_filter(model.page_path)

    @app.template_filter()
    def local(moment: int):
        return times.local(moment, config.timezone)

    versions = {
        path.name: hashlib.sha256(path.read_bytes()).hexdigest()[:12]
        for path in Path(app.static_folder).iterdir()
    }

    @app.template_global()
    def asset(name: str) -> str:
        """The URL of a static file. It changes with the content, so it is cached for long."""
        return url_for("static", filename=name, v=versions[name])

    @app.before_request
    def refuse_other_sites() -> None:
        # Browsers send Origin with every POST and scripts of other sites cannot forge it.
        if request.method == "POST" and request.headers.get("Origin") != config.origin:
            abort(403, "Changes are only possible from the list itself.")

    @app.after_request
    def add_headers(response: Response) -> Response:
        response.headers.update(SECURITY_HEADERS)
        if request.endpoint != "static" or response.status_code >= 400:
            response.headers["Cache-Control"] = "no-store"
        return response

    @app.get("/")
    def index() -> str:
        with Store.open(config.state) as store:
            view = read_overview(store, config)
        return render_overview(view, request.args.get("notice"))

    @app.post("/done")
    def done():
        engine, url, revision = read_entry()
        with Store.open(config.state) as store:
            ticked = store.tick(engine, url, revision, config.now())
        return answer("done" if ticked else "changed")

    @app.post("/undo")
    def undo():
        engine, url, revision = read_entry()
        with Store.open(config.state) as store:
            reopened = store.untick(engine, url, revision)
        return answer("reopened" if reopened else "changed")

    registry = CollectorRegistry()
    registry.register(StateCollector(config.state))

    @app.get("/metrics")
    def metrics() -> Response:
        return Response(generate_latest(registry), content_type=CONTENT_TYPE_LATEST)

    @app.errorhandler(StateMissing)
    def state_missing(_error: StateMissing) -> tuple[str, int]:
        next_run = times.next_run(config.now(), config.interval_hours, config.timezone)
        return render_template("creating.html", next_run=next_run), 503

    @app.errorhandler(StateUnusable)
    @app.errorhandler(sqlite3.Error)
    def state_unusable(error: Exception) -> tuple[str, int]:
        app.logger.error("state not usable: %s: %s", type(error).__name__, error)
        text = (
            "The state could not be read or written. Nothing was changed, the journal of the"
            " service has the details."
        )
        return render_template("message.html", title="State not usable", text=text), 500

    @app.errorhandler(HTTPException)
    def refused(error: HTTPException) -> Response:
        response = error.get_response()  # keeps headers such as Allow
        response.data = render_template(
            "message.html", title=error.name, text=error.description
        )
        return response

    return app


def make_server(app: Flask, host: str, port: int):
    """A Waitress server for the application. `run()` serves until the process is stopped."""
    return create_server(
        app,
        host=host,
        port=port,
        ident=None,
        max_request_body_size=MAX_FORM_BYTES,
        channel_timeout=IDLE_CONNECTION_SECONDS,
    )
