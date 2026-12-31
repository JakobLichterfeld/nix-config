"""The web list, over HTTP with the server that is used in production."""

import http.client
import json
import re
import tempfile
import threading
import unittest
from pathlib import Path
from urllib.parse import urlencode
from zoneinfo import ZoneInfo

from prometheus_client.parser import text_string_to_metric_families
from search_submission.model import SITE, Engine, LastReading, Page, PageProblem
from search_submission.store import CheckedInspection, LastRun, Store
from search_submission.web import (
    Overview,
    WebConfig,
    create_app,
    make_server,
    render_overview,
)
from waitress import wasyncore

from .fakes import DAY, HOUR, NOON

ORIGIN = "https://list.example.org"
BERLIN = ZoneInfo("Europe/Berlin")
A = "https://example.com/a?x=1&y=2"
OVERDUE_AFTER_SECONDS = 45_000  # 12.5 hours


def web_config(state):
    return WebConfig(state, ORIGIN, 6, OVERDUE_AFTER_SECONDS, BERLIN, lambda: NOON)


def page(url=A, title="Page A", revision=NOON - HOUR, removed=False):
    return Page(url, url, title, revision, removed, revision)


class WebTest(unittest.TestCase):
    def setUp(self):
        directory = tempfile.TemporaryDirectory()
        self.addCleanup(directory.cleanup)
        self.path = Path(directory.name) / "state.sqlite"
        app = create_app(web_config(self.path))
        self.server = make_server(app, "127.0.0.1", 0)
        thread = threading.Thread(target=self.server.run, daemon=True)
        thread.start()
        self.addCleanup(thread.join, 5)
        self.addCleanup(self.stop_server)

    def stop_server(self):
        """The loop of the server ends as soon as it has no sockets left."""

        def close_sockets():
            self.server.task_dispatcher.shutdown()
            wasyncore.close_all(self.server._map)

        self.server.trigger.pull_trigger(close_sockets)

    def create(self, pages):
        with Store.open(self.path, create=True) as store:
            store.save_reading(pages, LastReading(1, {}), [Engine.BING])
            store.save_run([], NOON - HOUR)

    def request(self, method, path, body=None, headers=None):
        connection = http.client.HTTPConnection(
            "127.0.0.1", self.server.effective_port, timeout=5
        )
        self.addCleanup(connection.close)
        connection.request(method, path, body, headers or {})
        response = connection.getresponse()
        return response, response.read().decode()

    def post(self, path, fields=None, origin=ORIGIN, accept="text/html"):
        fields = {"engine": "brave", "url": A, "revision": NOON - HOUR} | (fields or {})
        headers = {
            "Accept": accept,
            "Content-Type": "application/x-www-form-urlencoded",
        }
        if origin is not None:
            headers["Origin"] = origin
        return self.request("POST", path, urlencode(fields), headers)

    def done(self):
        with Store.open(self.path) as store:
            return store.done(Engine.BRAVE)

    # --- reading

    def test_list(self):
        self.create([page()])
        response, text = self.request("GET", "/")
        self.assertEqual(response.status, 200)
        self.assertIn("Page A", text)
        self.assertIn('data-copy="https://example.com/a?x=1&amp;y=2"', text)
        self.assertIn("default-src 'none'", response.headers["Content-Security-Policy"])
        self.assertEqual(response.headers["Cache-Control"], "no-store")

    def test_nothing_is_inlined_that_the_policy_would_block(self):
        self.create([page(), page("https://example.com/b", removed=True)])
        _, text = self.request("GET", "/")
        self.assertNotRegex(text, r"\sstyle=|\son\w+=|<style")
        self.assertNotRegex(text, r"<script(?![^>]*\ssrc=)")

    def test_content_of_the_site_is_escaped(self):
        self.create(
            [page(title='<script>alert("x")</script>', url='https://example.com/"><b>')]
        )
        _, text = self.request("GET", "/")
        self.assertNotIn("<script>alert", text)
        self.assertNotIn('"><b>', text)

    def test_assets_are_served_from_the_page(self):
        self.create([])
        _, text = self.request("GET", "/")
        paths = re.findall(r'(?:src|href)="(/static/[^"]+)"', text)
        self.assertEqual(len(paths), 4)
        for path in paths:
            response, content = self.request("GET", path)
            self.assertEqual(response.status, 200)
            self.assertTrue(content)
            self.assertIn("max-age=31536000", response.headers["Cache-Control"])
            self.assertIn("default-src", response.headers["Content-Security-Policy"])

    def test_unknown_paths(self):
        for path in ("/x", "/static/../web.py", "/static/%2e%2e/web.py", "/static/x"):
            response, text = self.request("GET", path)
            self.assertEqual(response.status, 404)
            self.assertIn("Back to the list", text)
            self.assertIn("text/html", response.headers["Content-Type"])
            self.assertEqual(response.headers["Cache-Control"], "no-store")
        self.assertEqual(self.post("/x")[0].status, 404)
        response, _ = self.request("GET", "/done")
        self.assertEqual(response.status, 405)
        self.assertIn("POST", response.headers["Allow"])

    def test_head_has_no_body(self):
        self.create([])
        response, text = self.request("HEAD", "/")
        self.assertEqual((response.status, text), (200, ""))

    def test_without_state(self):
        response, text = self.request("GET", "/")
        self.assertEqual(response.status, 503)
        self.assertIn("The list is being created", text)
        self.assertIn("the next one starts at about 18:00", text)
        self.assertEqual(self.post("/done")[0].status, 503)
        self.assertEqual(self.metrics(), {})
        self.assertFalse(self.path.exists())

    def test_state_before_the_end_of_the_first_run(self):
        with Store.open(self.path, create=True):
            pass
        response, text = self.request("GET", "/")
        self.assertEqual(response.status, 200)
        self.assertIn("The list is being created", text)
        self.assertIn("the next one starts at about 18:00", text)
        self.assertNotIn("othing to do", text)

    def test_unreadable_state(self):
        self.path.write_bytes(b"not a database, but long enough to look at" * 50)
        for path in ("/", "/metrics"):  # so the scrape fails and TargetDown reports it
            with self.subTest(path), self.assertLogs("search_submission.web", "ERROR"):
                response, text = self.request("GET", path)
                self.assertEqual(response.status, 500)
                self.assertIn("State not usable", text)

    def metrics(self):
        """What Prometheus reads, by name and labels."""
        response, text = self.request("GET", "/metrics")
        self.assertEqual(response.status, 200)
        self.assertTrue(response.headers["Content-Type"].startswith("text/plain; ver"))
        return {
            (sample.name, sample.labels.get("engine")): sample.value
            for family in text_string_to_metric_families(text)
            for sample in family.samples
        }

    def test_metrics(self):
        self.create([page()])
        open_entries = "search_submission_open_entries"
        last_run = "search_submission_last_run_timestamp_seconds"
        self.assertEqual(
            self.metrics(),
            {
                (open_entries, "bing"): 0,
                (open_entries, "google"): 1,
                (open_entries, "brave"): 1,
                (last_run, None): (NOON - HOUR) / 1000,
            },
        )
        # Read anew for every scrape
        self.post("/done")
        with Store.open(self.path) as store:
            store.save_run([], NOON + 1)
        self.assertEqual(self.metrics()[open_entries, "brave"], 0)
        self.assertEqual(self.metrics()[last_run, None], (NOON + 1) / 1000)

    def test_metrics_before_the_end_of_the_first_run(self):
        with Store.open(self.path, create=True):
            pass
        names = {name for name, _ in self.metrics()}
        self.assertEqual(names, {"search_submission_open_entries"})

    # --- changing

    def test_tick_and_undo_without_javascript(self):
        self.create([page()])
        response, _ = self.post("/done")
        self.assertEqual(
            (response.status, response.headers["Location"]), (303, "/?notice=done")
        )
        self.assertEqual(self.done(), {A: NOON - HOUR})
        self.assertIn("Recently done", self.request("GET", "/?notice=done")[1])
        response, _ = self.post("/undo")
        self.assertEqual(response.headers["Location"], "/?notice=reopened")
        self.assertEqual(self.done(), {})

    def test_tick_with_javascript(self):
        self.create([page()])
        response, text = self.post("/done", accept="application/json")
        self.assertEqual((response.status, json.loads(text)), (200, {"result": "done"}))

    def test_tick_of_an_outdated_version(self):
        self.create([page()])
        with Store.open(self.path) as store:
            store.save_reading([page(revision=NOON)], LastReading(5, {}))
        response, text = self.post("/done", accept="application/json")
        self.assertEqual(
            (response.status, json.loads(text)), (409, {"result": "changed"})
        )
        self.assertEqual(self.post("/done")[0].headers["Location"], "/?notice=changed")
        self.assertEqual(self.done(), {})

    def test_undo_of_an_entry_that_is_not_closed_by_hand_any_more(self):
        self.create([page()])
        response, text = self.post("/undo", accept="application/json")
        self.assertEqual(
            (response.status, json.loads(text)), (409, {"result": "changed"})
        )
        _, text = self.request("GET", "/?notice=changed")
        self.assertIn("The entry has changed in the meantime.", text)

    def test_other_sites_cannot_change_anything(self):
        self.create([page()])
        for origin in (
            None,
            "null",
            "https://evil.test",
            f"{ORIGIN}.evil.test",
            "http://list.example.org",
        ):
            with self.subTest(origin):
                self.assertEqual(self.post("/done", origin=origin)[0].status, 403)
        self.assertEqual(self.done(), {})

    def test_invalid_input(self):
        self.create([page()])
        for fields in (
            {"engine": "bing"},
            {"engine": "x"},
            {"revision": "x"},
            {"revision": -1},
            {"revision": 2**63},
            {"revision": "9" * 5000},
        ):
            with self.subTest(fields):
                self.assertEqual(self.post("/done", fields)[0].status, 400)
        form = {
            "Origin": ORIGIN,
            "Content-Type": "application/x-www-form-urlencoded",
        }
        for body in (
            b"",
            b"\xff\xfe",
            b"engine=brave&revision=1",
            b"engine=brave&url=x",
            b"url=x&revision=1",
        ):
            with self.subTest(body):
                response, _ = self.request("POST", "/done", body, form)
                self.assertEqual(response.status, 400)
        self.assertEqual(self.post("/done", {"url": "x" * 9000})[0].status, 413)
        self.assertEqual(self.done(), {})


class RendererTest(unittest.TestCase):
    def setUp(self):
        self.app = create_app(web_config(Path("x")))

    def render(
        self,
        *,
        brave=(),
        google=(),
        bing=(),
        problems=(),
        last_run=None,
        now=NOON,
        inspections=None,
    ):
        view = Overview(
            open={
                Engine.BRAVE: list(brave),
                Engine.GOOGLE: list(google),
                Engine.BING: list(bing),
            },
            page_problems=list(problems),
            inspections=inspections or {},
            ticked=[],
            last_run=last_run,
            now=now,
            overdue_after_seconds=OVERDUE_AFTER_SECONDS,
            next_run="18:00",
        )
        with self.app.test_request_context():
            return render_overview(view)

    def text(self, markup):
        return " ".join(re.sub(r"<[^>]+>", " ", markup).split())

    def test_nothing_open(self):
        text = self.render(last_run=LastRun(NOON - HOUR, []))
        self.assertIn("Everything is submitted", text)
        self.assertIn("<title>Submissions</title>", text)

    def test_bing_waiting_is_shown_but_needs_no_action(self):
        text = self.render(bing=[page()])
        self.assertIn("in the next run", text)
        self.assertNotIn('href="#bing"', text)

    def test_nothing_is_called_submitted_while_something_waits(self):
        for view in (
            self.render(bing=[page()]),
            self.render(last_run=LastRun(NOON, ["sitemap: no answer"])),
        ):
            self.assertIn("Nothing for you to do", view)
            self.assertNotIn("Everything is submitted", view)

    def test_removed_pages_are_listed_apart(self):
        removed = page("https://example.com/gone", "Old page", removed=True)
        text = self.text(self.render(brave=[page(), removed]))
        self.assertLess(text.index("Page A"), text.index("These pages no longer exist"))
        self.assertLess(
            text.index("These pages no longer exist"), text.index("Old page")
        )

    def test_status(self):
        cases = [
            (None, "First run not finished yet"),
            (LastRun(NOON - 2 * HOUR, []), "Last run 2 h ago"),
            (
                LastRun(NOON - 2 * HOUR, ["Bing: X"]),
                "Last run failed 2 h ago",
            ),
            (LastRun(NOON - 45_000_000, []), "Last run 12 h ago"),
            (LastRun(NOON - 45_000_001, []), "Overdue, last run 12 h ago"),
        ]
        for last_run, expected in cases:
            with self.subTest(expected):
                text = self.text(self.render(brave=[page()], last_run=last_run))
                self.assertIn(expected, text)

    def test_problems_with_pages_are_no_failure(self):
        problem = PageProblem(SITE, A, "<b> HTTP 500", NOON - 6 * HOUR, False)
        text = self.render(problems=[problem], last_run=LastRun(NOON, []))
        self.assertIn('data-state="good"', text)
        self.assertNotIn("The last run failed", text)
        self.assertNotIn("Everything is submitted", text)
        self.assertIn(
            "Pages with problems The other pages are not affected.", self.text(text)
        )
        self.assertIn(
            "/a?x=1&amp;y=2 &lt;b&gt; HTTP 500 noticed 6 h ago", self.text(text)
        )

    def test_faults_are_escaped(self):
        self.assertIn("&lt;b&gt;", self.render(last_run=LastRun(NOON, ["<b>"])))

    def test_exact_time_is_local(self):
        self.assertIn("5 Jan 2026, 13:00", self.render(brave=[page(revision=NOON)]))

    def test_google_facts(self):
        link = "https://search.google.com/search-console/inspect?a=1&b=2"
        known = CheckedInspection(NOON, NOON - DAY, "Crawled – <x>", link)
        text = self.render(google=[page()], inspections={A: known})
        self.assertIn("inspect?a=1&amp;b=2", text)
        self.assertIn("crawled 1 day ago", self.text(text))
        self.assertIn("Crawled – &lt;x&gt;", text)
        self.assertIn("not checked yet", self.render(google=[page()]))
        failed = CheckedInspection(NOON, None, None, None)
        text = self.render(google=[page()], inspections={A: failed})
        self.assertIn("not checked yet", text)


if __name__ == "__main__":
    unittest.main()
