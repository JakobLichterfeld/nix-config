"""The command line, with a site and search engines in memory."""

import contextlib
import http.client
import io
import json
import signal
import socket
import sqlite3
import subprocess
import sys
import tempfile
import time
import unittest
from pathlib import Path
from unittest import mock

from search_submission import __main__ as command_line
from search_submission.engines import GOOGLE_SITES_API, AccessError, EngineError
from search_submission.fetch import Response

from .fakes import DAY, NOON, FakeFetcher, FakeSite, World, url

SOURCE = Path(__file__).parent.parent


class CommandLineTest(unittest.TestCase):
    def setUp(self):
        directory = tempfile.TemporaryDirectory()
        self.addCleanup(directory.cleanup)
        self.state_dir = Path(directory.name) / "state"
        self.state_dir.mkdir()
        self.config = Path(directory.name) / "config.json"
        settings = {
            "site_url": "https://example.com/",
            "state_dir": str(self.state_dir),
            "list_url": "https://list.example.org",
            "listen_address": "127.0.0.1",
            "listen_port": 0,
            "interval_hours": 6,
            "overdue_after_seconds": 45_000,
            "timezone": "Europe/Berlin",
            "mail_sender_name": "Sender",
            "mail_sender": "from@example.org",
            "mail_recipient": "to@example.org",
        }
        self.settings = settings
        self.config.write_text(json.dumps(settings))
        self.world = World()
        self.world.site.publish("/a", NOON - DAY)

    def call(self, command):
        """Exit status and everything printed."""
        output = io.StringIO()
        with (
            mock.patch("sys.argv", ["x", "--config", str(self.config), command]),
            mock.patch.object(
                command_line, "build_services", lambda _: self.world.services
            ),
            mock.patch("time.sleep"),
            contextlib.redirect_stdout(output),
            contextlib.redirect_stderr(output),
        ):
            return command_line.main(), output.getvalue()

    def files(self):
        return [path.name for path in self.state_dir.iterdir()]

    def test_dry_run_before_the_first_run_stores_nothing(self):
        status, output = self.call("dry-run")
        self.assertEqual(status, 0)
        self.assertIn("No state yet", output)
        self.assertIn("Bing: 0 due", output)
        self.assertIn(f"Brave: 1 due\n  current  {url('/a')}", output)
        self.assertEqual(self.files(), [])

    def test_dry_run_compares_with_the_state(self):
        self.call("run")
        self.world.site.publish("/a", NOON)
        self.world.site.publish("/b", NOON)
        self.world.site.publish("/c", NOON)
        self.call("run")
        self.world.site.publish("/b", NOON + DAY)
        self.world.site.delete("/c")
        before = (self.state_dir / "state.sqlite").read_bytes()
        status, output = self.call("dry-run")
        self.assertEqual(status, 0)
        self.assertIn(
            f"Bing: 2 due\n  removed  {url('/c')}\n  current  {url('/b')}\n", output
        )
        self.assertNotIn("No state yet", output)
        self.assertEqual((self.state_dir / "state.sqlite").read_bytes(), before)

    def test_dry_run_without_a_sitemap(self):
        self.world.fetcher.answers[url("/sitemap.xml")] = Response(503, {}, b"")
        self.assertEqual(
            self.call("dry-run"),
            (
                1,
                "No state yet, the first run creates it.\nsitemap answers with HTTP 503\n",
            ),
        )

    def test_dry_run_with_a_fault(self):
        self.world.fetcher.answers[url("/a")] = Response(500, {}, b"")
        self.world.site.publish("/b", NOON - DAY)
        self.world.site.publish("/c", NOON - DAY)
        self.world.fetcher.answers[url("/b")] = Response(500, {}, b"")
        status, output = self.call("dry-run")
        self.assertEqual(status, 1)
        self.assertIn("site: 2 of 3 pages fail", output)

    def test_state_of_another_version(self):
        self.call("run")
        db = sqlite3.connect(self.state_dir / "state.sqlite")
        db.execute("PRAGMA user_version = 99")
        db.close()
        for command in ("run", "dry-run"):
            self.assertEqual(
                self.call(command), (1, "state not usable: schema 99, expected 1\n")
            )

    def test_dry_run_that_may_not_read_the_state(self):
        self.call("run")
        requests = len(self.world.fetcher.requests)
        self.addCleanup(self.state_dir.chmod, 0o700)
        self.state_dir.chmod(0)
        self.assertEqual(
            self.call("dry-run"),
            (1, "state not usable: unable to open database file\n"),
        )
        self.assertEqual(len(self.world.fetcher.requests), requests)

    def test_first_run_creates_the_state(self):
        status, output = self.call("run")
        self.assertEqual(status, 0)
        self.assertIn("No stored pages yet", output)
        self.assertEqual(self.files(), ["state.sqlite"])
        status, output = self.call("run")
        self.assertEqual(
            (status, output), (0, "Run finished, faults: 0, pages with problems: 0\n")
        )

    def test_problem_with_a_page_does_not_fail_the_run(self):
        self.world.site.publish("/b", NOON - DAY)
        self.world.fetcher.answers[url("/b")] = Response(500, {}, b"")
        for command in ("dry-run", "run"):
            status, output = self.call(command)
            self.assertEqual(status, 0)
            self.assertEqual(output.count("page /b: answers with HTTP 500\n"), 1)
        self.assertTrue(
            output.endswith("Run finished, faults: 0, pages with problems: 1\n")
        )

    def test_lasting_fault_fails_the_run(self):
        self.world.google.sitemap_failure = EngineError("X")
        status, output = self.call("run")
        self.assertEqual(status, 1)
        self.assertEqual(output.count("Google: X\n"), 3)
        self.assertTrue(
            output.endswith("Run finished, faults: 1, pages with problems: 0\n")
        )

    def test_web_list_as_a_process(self):
        with socket.create_server(("127.0.0.1", 0)) as free:
            port = free.getsockname()[1]
        self.config.write_text(json.dumps(self.settings | {"listen_port": port}))
        self.call("run")
        arguments = ["-m", "search_submission", "--config", str(self.config), "serve"]
        server = subprocess.Popen([sys.executable, *arguments], cwd=SOURCE)
        self.addCleanup(server.wait)
        self.addCleanup(server.kill)
        connection = http.client.HTTPConnection("127.0.0.1", port, timeout=5)
        self.addCleanup(connection.close)
        for _ in range(200):
            try:
                connection.request("GET", "/")
                break
            except ConnectionRefusedError:  # not listening yet
                connection.close()
                time.sleep(0.05)
        response = connection.getresponse()
        self.assertEqual(response.status, 200)
        self.assertIn(url("/a"), response.read().decode())
        connection.close()
        server.send_signal(signal.SIGTERM)
        self.assertEqual(server.wait(5), -signal.SIGTERM)


class ServicesTest(unittest.TestCase):
    """What the job really works with."""

    def setUp(self):
        directory = tempfile.TemporaryDirectory()
        self.addCleanup(directory.cleanup)
        self.credentials = Path(directory.name)
        self.fetcher = FakeFetcher()
        self.config = command_line.Config(
            site_url="https://example.com/",
            state_dir="/x",
            list_url="https://list.example.org",
            listen_address="127.0.0.1",
            listen_port=1,
            interval_hours=6,
            overdue_after_seconds=1,
            timezone="Europe/Berlin",
            mail_sender_name="Sender",
            mail_sender="from@example.org",
            mail_recipient="to@example.org",
        )

    def build(self):
        environment = {"CREDENTIALS_DIRECTORY": str(self.credentials)}
        with (
            mock.patch.dict("os.environ", environment),
            mock.patch.object(command_line, "Fetcher", lambda: self.fetcher),
        ):
            return command_line.build_services(self.config)

    def test_each_service_gets_its_own_key(self):
        for name in ("bing-api-key", "google-service-account"):
            (self.credentials / name).write_text(f"{name.replace('-', '')}\n")
        self.fetcher.session = "SESSION"
        services = self.build()

        with self.assertRaises(EngineError):  # the site in memory answers with 404
            services.bing().submit_urls([url("/a")])
        _, address, _, body = self.fetcher.requests[-1]
        self.assertIn("apikey=bingapikey", address)
        self.assertEqual(json.loads(body)["siteUrl"], "https://example.com")

        with mock.patch("subprocess.run") as run:
            run.return_value.returncode = 0
            services.mailer.send("s", "t")
        ((command,), options) = run.call_args
        self.assertEqual(command[-3:], ["from@example.org", "--", "to@example.org"])
        self.assertIn(b"From: Sender <from@example.org>\n", options["input"])

        known = {"siteUrl": "https://example.com/", "permissionLevel": "siteOwner"}
        self.fetcher.answers[GOOGLE_SITES_API] = Response(
            200, {}, json.dumps({"siteEntry": [known]}).encode()
        )
        with mock.patch.object(command_line, "service_account_token") as token:
            token.return_value = lambda: "TOKEN"
            with self.assertRaises(EngineError):
                services.google().submit_sitemap(url("/sitemap.xml"))
        self.assertIn(
            "/sites/https%3A%2F%2Fexample.com%2F/", self.fetcher.requests[-1][1]
        )
        token.assert_called_once_with(
            "SESSION", self.credentials / "google-service-account"
        )

        FakeSite(self.fetcher).publish("/a", NOON)
        reading = services.site.read(services.now() + DAY)
        self.assertEqual([seen.url for seen in reading.observations], [url("/a")])
        self.assertAlmostEqual(services.now() / 1000, time.time(), delta=5)
        self.assertEqual(services.max_inspections, 166)
        self.assertEqual(services.list_url, "https://list.example.org")

    def test_missing_keys_are_named(self):
        self.fetcher.session = None
        services = self.build()
        for service, name in (
            (services.bing, "API key"),
            (services.google, "service account key"),
        ):
            with self.assertRaisesRegex(AccessError, f"^{name} is missing"):
                service()


if __name__ == "__main__":
    unittest.main()
