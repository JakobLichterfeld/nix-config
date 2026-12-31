"""Fetcher and engine clients against servers on the loopback interface, mail with a sendmail
that only stores it."""

import email
import email.policy
import io
import json
import logging
import os
import socketserver
import tempfile
import threading
import unittest
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from pathlib import Path
from unittest import mock

from cryptography.hazmat.primitives import serialization
from cryptography.hazmat.primitives.asymmetric import rsa
from search_submission import engines, fetch, mailer
from search_submission.engines import AccessError, Bing, EngineError, Google
from search_submission.fetch import Fetcher, FetchError, Response
from search_submission.mailer import Mailer, MailError
from search_submission.model import Engine, Inspection, Mail

KEY = "0123456789abcdef0123456789abcdef"
SECRET_TEXT = "SECRETTEXT"
SITE_URL = "https://example.com/"


class LocalServer:
    """Answers each request with the next of the given (status, headers, body)."""

    def __init__(self, test, answers):
        self.requests = []
        remaining = list(answers)
        outer = self

        class Handler(BaseHTTPRequestHandler):
            def handle_any(self):
                length = int(self.headers.get("Content-Length") or 0)
                outer.requests.append(
                    (
                        self.command,
                        self.path,
                        dict(self.headers),
                        self.rfile.read(length),
                    )
                )
                status, headers, body = remaining.pop(0)
                self.send_response(status)
                for name, value in headers.items():
                    self.send_header(name, value)
                self.send_header("Content-Length", str(len(body)))
                self.end_headers()
                self.wfile.write(body)

            do_GET = do_POST = do_PUT = handle_any

            def log_message(self, *args):
                pass

        server = ThreadingHTTPServer(("127.0.0.1", 0), Handler)
        threading.Thread(target=server.serve_forever, args=(0.01,), daemon=True).start()
        test.addCleanup(server.server_close)
        test.addCleanup(server.shutdown)
        self.url = f"http://127.0.0.1:{server.server_port}"


def fetcher_without_pauses(test):
    """A fetcher and the list of the pauses it would have made."""
    fetcher, pauses = Fetcher(), []
    test.addCleanup(fetcher.session.close)
    sleep = mock.patch("time.sleep", pauses.append)
    sleep.start()
    test.addCleanup(sleep.stop)
    return fetcher, pauses


class FetcherTest(unittest.TestCase):
    def setUp(self):
        self.fetcher, self.pauses = fetcher_without_pauses(self)

    def test_redirect_is_returned_and_not_followed(self):
        server = LocalServer(self, [(301, {"Location": "/new"}, b"")])
        response = self.fetcher.request("GET", f"{server.url}/old")
        self.assertEqual((response.status, response.headers["location"]), (301, "/new"))
        self.assertEqual(len(server.requests), 1)

    def test_passing_failure_is_retried(self):
        for method in ("GET", "POST", "PUT"):
            with self.subTest(method):
                self.pauses.clear()
                server = LocalServer(
                    self, [(503, {}, b""), (429, {}, b""), (200, {}, b"ok")]
                )
                response = self.fetcher.request(method, server.url, body=b"x")
                self.assertEqual(response.body, b"ok")
                self.assertEqual(
                    [request[3] for request in server.requests], [b"x"] * 3
                )
                self.assertEqual(self.pauses, [10])

    def test_only_passing_failures_are_retried(self):
        for status, attempts in (
            (429, 2),
            (500, 2),
            (502, 2),
            (503, 2),
            (504, 2),
            (403, 1),
            (404, 1),
            (501, 1),
        ):
            with self.subTest(status):
                server = LocalServer(self, [(status, {}, b""), (200, {}, b"")])
                self.fetcher.request("GET", server.url)
                self.assertEqual(len(server.requests), attempts)

    def test_server_does_not_decide_how_long_to_wait(self):
        later = {"Retry-After": "86400"}
        server = LocalServer(self, [(503, later, b""), (200, {}, b"ok")])
        self.assertEqual(self.fetcher.request("GET", server.url).body, b"ok")
        self.assertEqual(self.pauses, [])

    def test_lasting_failure_is_returned(self):
        server = LocalServer(self, [(503, {}, b"")] * 3)
        self.assertEqual(self.fetcher.request("GET", server.url).status, 503)
        self.assertEqual(len(server.requests), 3)

    def test_refused_request_is_not_repeated(self):
        server = LocalServer(self, [(400, {}, b"no")])
        response = self.fetcher.request("POST", server.url, body=b"x")
        self.assertEqual((response.status, response.body), (400, b"no"))
        self.assertEqual(len(server.requests), 1)

    def test_empty_body_is_announced_as_such(self):
        server = LocalServer(self, [(204, {}, b"")])
        self.fetcher.request("PUT", server.url, body=b"")
        self.assertEqual(server.requests[0][2]["Content-Length"], "0")

    def test_requests_reveal_and_remember_nothing(self):
        cookie = {"Set-Cookie": "visitor=1; Path=/"}
        server = LocalServer(self, [(200, cookie, b""), (200, {}, b"")])
        environment = {"http_proxy": "http://127.0.0.1:1"}
        with mock.patch.dict("os.environ", environment, clear=True):
            for _ in range(2):
                self.fetcher.request("GET", server.url)
        for _, _, headers, _ in server.requests:
            self.assertNotIn("Cookie", headers)
            self.assertEqual(headers["User-Agent"], fetch.USER_AGENT)

    def test_no_connection(self):
        with self.assertRaises(FetchError) as caught:
            self.fetcher.request("GET", "http://127.0.0.1:1/")
        self.assertEqual(str(caught.exception), "no answer (NewConnectionError)")

    def test_silent_server(self):
        listener = socketserver.TCPServer(
            ("127.0.0.1", 0), None
        )  # accepts, never answers
        self.addCleanup(listener.server_close)
        with (
            mock.patch.object(fetch, "TIMEOUT_SECONDS", 0.05),
            self.assertRaisesRegex(FetchError, "ReadTimeoutError"),
        ):
            self.fetcher.request(
                "GET", f"http://127.0.0.1:{listener.server_address[1]}"
            )

    def test_answer_that_breaks_off(self):
        server = LocalServer(self, [(200, {"Content-Encoding": "gzip"}, b"no gzip")])
        with self.assertRaises(FetchError):
            self.fetcher.request("GET", server.url)

    def test_errors_never_contain_the_url(self):
        for url in (
            f"http://127.0.0.1:1/?apikey={SECRET_TEXT}",
            f"http://127.0.0.1:1/?apikey={SECRET_TEXT} x",
            f"http://127.0.0.1:1/?apikey={SECRET_TEXT}\nx",
            f"http://127.0.0.1:port/{SECRET_TEXT}",
            f"http://[{SECRET_TEXT}/",
            f"{SECRET_TEXT}://host/",
            SECRET_TEXT,
        ):
            with self.subTest(url), self.assertRaises(FetchError) as caught:
                self.fetcher.request("GET", url)
            error = caught.exception
            self.assertNotIn(SECRET_TEXT, repr(error))
            self.assertIsNone(error.__cause__)
            self.assertTrue(error.__suppress_context__)

    def test_log_never_contains_the_url(self):
        output = io.StringIO()
        handler = logging.StreamHandler(output)
        root = logging.getLogger()
        self.addCleanup(root.setLevel, root.level)
        self.addCleanup(root.removeHandler, handler)
        root.addHandler(handler)
        root.setLevel(logging.DEBUG)
        path = f"/?apikey={SECRET_TEXT}"
        server = LocalServer(self, [(503, {}, b""), (200, {}, b"")])
        self.fetcher.request("GET", f"{server.url}{path}")
        with self.assertRaises(FetchError):
            self.fetcher.request("GET", f"http://127.0.0.1:1{path}")
        self.assertNotIn(SECRET_TEXT, output.getvalue())

    def test_oversized_answer_is_refused(self):
        with mock.patch.object(fetch, "MAX_BYTES", 10):
            server = LocalServer(self, [(200, {}, b"x" * 10), (200, {}, b"x" * 11)])
            self.assertEqual(len(self.fetcher.request("GET", server.url).body), 10)
            with self.assertRaisesRegex(FetchError, "too large"):
                self.fetcher.request("GET", server.url)


class Recorder:
    """A fetcher that returns one fixed answer."""

    def __init__(self, answer):
        self.answer = answer
        self.requests = []

    def request(self, method, url, *, headers=None, body=None):
        self.requests.append((method, url, headers, body))
        if isinstance(self.answer, Exception):
            raise self.answer
        return self.answer


def answer(status, data):
    return Response(status, {}, json.dumps(data).encode())


class BingTest(unittest.TestCase):
    def submit(self, response, urls=("https://example.com/a",)):
        fetcher = Recorder(response)
        Bing(fetcher, SITE_URL, KEY).submit_urls(urls)
        return fetcher.requests[0]

    def test_request(self):
        method, url, _, body = self.submit(answer(200, {"d": None}))
        self.assertEqual(method, "POST")
        self.assertEqual(url, f"{engines.BING_API}/SubmitUrlBatch?apikey={KEY}")
        self.assertEqual(
            json.loads(body),
            {"siteUrl": "https://example.com", "urlList": ["https://example.com/a"]},
        )

    def test_sitemap_request(self):
        fetcher = Recorder(answer(200, {"d": None}))
        Bing(fetcher, SITE_URL, KEY).submit_sitemap("https://example.com/sitemap.xml")
        self.assertIn("/SubmitFeed?", fetcher.requests[0][1])
        self.assertEqual(
            json.loads(fetcher.requests[0][3])["feedUrl"],
            "https://example.com/sitemap.xml",
        )

    def test_only_the_documented_answer_is_a_success(self):
        for response in (
            answer(200, {}),
            answer(200, {"d": []}),
            answer(200, {"d": None, "x": 1}),
            answer(200, None),
            answer(202, {"d": None}),
            Response(200, {}, b""),
            Response(200, {}, b"<html>"),
        ):
            with (
                self.subTest(response),
                self.assertRaisesRegex(EngineError, "unexpected answer .HTTP 20"),
            ):
                self.submit(response)

    def test_known_error_codes_are_named(self):
        with self.assertRaisesRegex(EngineError, "invalid key .HTTP 400, error code 3"):
            self.submit(answer(400, {"ErrorCode": 3, "Message": KEY}))
        with self.assertRaisesRegex(EngineError, "quota exceeded"):
            self.submit(answer(400, {"ErrorCode": 4}))

    def test_messages_never_contain_the_key(self):
        for response in (
            answer(400, {"ErrorCode": KEY, "Message": f"apikey={KEY}"}),
            FetchError("no answer (TimeoutError)"),
        ):
            with self.assertRaises(EngineError) as caught:
                self.submit(response)
            self.assertNotIn(KEY, repr(caught.exception))

    def test_more_than_500_urls_are_refused_before_the_request(self):
        fetcher = Recorder(answer(200, {"d": None}))
        with self.assertRaisesRegex(EngineError, "501 URLs"):
            Bing(fetcher, SITE_URL, KEY).submit_urls(["u"] * 501)
        self.assertEqual(fetcher.requests, [])
        Bing(fetcher, SITE_URL, KEY).submit_urls(["u"] * 500)
        self.assertEqual(len(fetcher.requests), 1)

    def test_unusable_key_is_refused_without_repeating_it(self):
        for key in ("", f"{KEY} x", f"{KEY}&x=1", f"<{KEY}>"):
            with self.subTest(key), self.assertRaises(AccessError) as caught:
                Bing(Recorder(None), SITE_URL, key)
            self.assertNotIn(KEY, str(caught.exception))


class GoogleRecorder(Recorder):
    """Answers the question for the properties separately, everything else with `answer`."""

    def __init__(self, answer, properties):
        super().__init__(answer)
        self.properties = Recorder(properties)

    def request(self, method, url, *, headers=None, body=None):
        if url == engines.GOOGLE_SITES_API:
            return self.properties.request(method, url, headers=headers, body=body)
        return super().request(method, url, headers=headers, body=body)


def properties(*levels):
    entries = [{"siteUrl": name, "permissionLevel": level} for name, level in levels]
    return answer(200, {"siteEntry": entries})


DOMAIN_PROPERTY = "sc-domain:example.com"


class GoogleTest(unittest.TestCase):
    def google(self, response, known=None):
        known = known or properties((SITE_URL, "siteFullUser"))
        fetcher = GoogleRecorder(response, known)
        return Google(fetcher, SITE_URL, lambda: "TOKEN"), fetcher

    def inspect(self, status, **result):
        google, _ = self.google(
            answer(200, {"inspectionResult": {"indexStatusResult": status, **result}})
        )
        return google.inspect("https://example.com/a")

    def test_sitemap_request(self):
        google, fetcher = self.google(Response(204, {}, b""))
        google.submit_sitemap("https://example.com/sitemap.xml")
        method, url, headers, _ = fetcher.requests[0]
        self.assertEqual(method, "PUT")
        self.assertEqual(
            url,
            "https://www.googleapis.com/webmasters/v3/sites/https%3A%2F%2Fexample.com%2F"
            "/sitemaps/https%3A%2F%2Fexample.com%2Fsitemap.xml",
        )
        self.assertEqual(headers["Authorization"], "Bearer TOKEN")

    def test_inspection(self):
        link = "https://search.google.com/search-console/inspect?resource_id=x&id=y"
        result = self.inspect(
            {
                "lastCrawlTime": "2026-01-05T12:00:00.123456789Z",
                "pageFetchState": "SUCCESSFUL",
                "coverageState": "Indexed",
            },
            inspectionResultLink=link,
        )
        self.assertEqual(result.last_crawl, 1_767_614_400_123)
        self.assertEqual(
            (result.fetched, result.coverage, result.link), (True, "Indexed", link)
        )

    def test_inspection_request(self):
        google, fetcher = self.google(
            answer(200, {"inspectionResult": {"indexStatusResult": {}}})
        )
        google.inspect("https://example.com/a")
        ((method, url, headers, body),) = fetcher.requests
        self.assertEqual((method, url), ("POST", engines.GOOGLE_INSPECT_API))
        self.assertEqual(headers["Content-Type"], "application/json")
        body = json.loads(body)
        self.assertEqual(body["inspectionUrl"], "https://example.com/a")
        self.assertEqual(body["siteUrl"], "https://example.com/")

    def used_property(self, *levels, site_url=SITE_URL):
        """The property a request for the website is made with."""
        inspected = answer(200, {"inspectionResult": {"indexStatusResult": {}}})
        fetcher = GoogleRecorder(inspected, properties(*levels))
        Google(fetcher, site_url, lambda: "TOKEN").inspect(f"{site_url}a")
        return json.loads(fetcher.requests[0][3])["siteUrl"]

    def test_both_kinds_of_property_are_used(self):
        for name in (SITE_URL, DOMAIN_PROPERTY):
            for level in ("siteOwner", "siteFullUser"):
                with self.subTest(name, level=level):
                    self.assertEqual(self.used_property((name, level)), name)

    def test_domain_property_contains_subdomains(self):
        used = self.used_property(
            (DOMAIN_PROPERTY, "siteOwner"), site_url="https://www.example.com/"
        )
        self.assertEqual(used, DOMAIN_PROPERTY)

    def test_property_without_sufficient_permission_is_passed_over(self):
        used = self.used_property(
            (SITE_URL, "siteUnverifiedUser"), (DOMAIN_PROPERTY, "siteOwner")
        )
        self.assertEqual(used, DOMAIN_PROPERTY)

    def test_sitemap_request_for_a_domain_property(self):
        google, fetcher = self.google(
            Response(204, {}, b""), properties((DOMAIN_PROPERTY, "siteOwner"))
        )
        google.submit_sitemap("https://example.com/sitemap.xml")
        self.assertEqual(
            fetcher.requests[0][1],
            "https://www.googleapis.com/webmasters/v3/sites/sc-domain%3Aexample.com"
            "/sitemaps/https%3A%2F%2Fexample.com%2Fsitemap.xml",
        )

    def test_properties_are_asked_for_once(self):
        google, fetcher = self.google(Response(204, {}, b""))
        for _ in range(2):
            google.submit_sitemap("https://example.com/sitemap.xml")
        self.assertEqual(len(fetcher.requests), 2)
        ((method, _, headers, body),) = fetcher.properties.requests
        self.assertEqual((method, body), ("GET", b""))
        self.assertEqual(headers["Authorization"], "Bearer TOKEN")

    def test_no_property_with_the_website(self):
        others = (
            "https://example.com/blog/",
            "http://example.com/",
            "https://www.example.com/",
            "sc-domain:www.example.com",
            "sc-domain:ample.com",
            "sc-domain:",
            "",
        )
        for known in (
            answer(200, {}),
            answer(200, {"siteEntry": [None, {}, {"siteUrl": 1}]}),
            *(properties((name, "siteOwner")) for name in others),
        ):
            google, fetcher = self.google(None, known)
            with (
                self.subTest(known.body),
                self.assertRaisesRegex(AccessError, "contains the website"),
            ):
                google.inspect("https://example.com/a")
            self.assertEqual(fetcher.requests, [])

    def test_property_without_sufficient_permission(self):
        for level in ("siteRestrictedUser", "siteUnverifiedUser", None):
            google, fetcher = self.google(None, properties((SITE_URL, level)))
            with (
                self.subTest(level),
                self.assertRaisesRegex(AccessError, "neither owner nor user"),
            ):
                google.inspect("https://example.com/a")
            self.assertEqual(fetcher.requests, [])

    def test_failed_question_for_the_properties_concerns_every_request(self):
        for known in (
            answer(403, {}),
            answer(500, {}),
            answer(200, {"siteEntry": None}),
            FetchError("no answer"),
        ):
            google, _ = self.google(None, known)
            with (
                self.subTest(known),
                self.assertRaisesRegex(AccessError, "^properties: "),
            ):
                google.submit_sitemap("https://example.com/sitemap.xml")

    def test_answer_without_details(self):
        self.assertEqual(self.inspect({}), Inspection(None, False, "", None))

    def test_never_crawled(self):
        result = self.inspect({"coverageState": "Unknown"})
        self.assertEqual(
            (result.last_crawl, result.fetched, result.link), (None, False, None)
        )

    def test_unexpected_link_is_dropped(self):
        for link in ("javascript:alert(1)", "https://search.google.com.evil.test/", 5):
            self.assertIsNone(self.inspect({}, inspectionResultLink=link).link)

    def test_unexpected_answers(self):
        for data in ({}, {"inspectionResult": None}, {"inspectionResult": {}}, []):
            google, _ = self.google(answer(200, data))
            with self.subTest(data), self.assertRaises(EngineError):
                google.inspect("https://example.com/a")
        with self.assertRaises(EngineError):
            self.inspect({"lastCrawlTime": "yesterday"})

    def test_refusals_that_concern_every_request(self):
        for status in (401, 403, 429):
            google, _ = self.google(answer(status, {}))
            with self.subTest(status), self.assertRaises(AccessError):
                google.inspect("https://example.com/a")

    def test_failures_that_concern_one_request(self):
        for response in (
            answer(300, {}),
            answer(404, {}),
            answer(500, {}),
            FetchError("no answer"),
        ):
            google, _ = self.google(response)
            with self.subTest(response), self.assertRaises(EngineError) as caught:
                google.submit_sitemap("https://example.com/sitemap.xml")
            self.assertNotIsInstance(caught.exception, AccessError)


class ServiceAccountTest(unittest.TestCase):
    """The real library with a throwaway key."""

    def setUp(self):
        directory = tempfile.TemporaryDirectory()
        self.addCleanup(directory.cleanup)
        self.path = Path(directory.name) / "account.json"
        self.session = fetcher_without_pauses(self)[0].session

    def write_account(self, token_uri):
        key = rsa.generate_private_key(public_exponent=65537, key_size=2048)
        pem = key.private_bytes(
            serialization.Encoding.PEM,
            serialization.PrivateFormat.PKCS8,
            serialization.NoEncryption(),
        )
        account = {
            "type": "service_account",
            "client_email": "job@project.iam.gserviceaccount.com",
            "private_key": pem.decode(),
            "token_uri": token_uri,
        }
        self.path.write_text(json.dumps(account))

    def test_token_is_fetched_once_and_reused(self):
        body = json.dumps(
            {"access_token": "T", "expires_in": 3600, "token_type": "Bearer"}
        )
        server = LocalServer(
            self, [(200, {"Content-Type": "application/json"}, body.encode())]
        )
        self.write_account(f"{server.url}/token")
        token = engines.service_account_token(self.session, self.path)
        self.assertEqual((token(), token()), ("T", "T"))
        ((method, path, _, form),) = server.requests
        self.assertEqual((method, path), ("POST", "/token"))
        self.assertIn(b"assertion=", form)

    def test_refused_login(self):
        body = json.dumps({"error": "invalid_grant", "error_description": SECRET_TEXT})
        server = LocalServer(self, [(400, {}, body.encode())])
        self.write_account(server.url)
        with self.assertRaises(AccessError) as caught:
            engines.service_account_token(self.session, self.path)()
        self.assertNotIn(SECRET_TEXT, str(caught.exception))

    def test_no_answer(self):
        self.write_account("http://127.0.0.1:1/token")
        with self.assertRaisesRegex(AccessError, "no answer"):
            engines.service_account_token(self.session, self.path)()

    def test_unusable_file(self):
        with self.assertRaisesRegex(AccessError, "service account key is missing"):
            engines.service_account_token(self.session, self.path)
        account = {"client_email": "x", "private_key": SECRET_TEXT, "token_uri": "x"}
        for content in (
            "",
            "{}",
            "[]",
            "null",
            "5",
            SECRET_TEXT,
            '{"private_key": "x"}',
            json.dumps(account),
            json.dumps(account | {"private_key": 1}),
            json.dumps(account | {"private_key": None}),
        ):
            self.path.write_text(content)
            with self.subTest(content), self.assertRaises(AccessError) as caught:
                engines.service_account_token(self.session, self.path)
            self.assertNotIn(SECRET_TEXT, str(caught.exception))


class MailTest(unittest.TestCase):
    def test_text(self):
        counts = {Engine.BRAVE: 2, Engine.GOOGLE: 0}
        subject, text = mailer.compose(Mail.NEW, counts, 0, "https://list.example.org")
        self.assertEqual(subject, "2 submissions open")
        self.assertIn("https://list.example.org", text)
        self.assertNotIn("Google", text)
        self.assertNotIn("problems", text)
        subject, text = mailer.compose(Mail.FIRST, counts, 1, "x")
        self.assertEqual(
            subject, "New list created: 2 submissions open, 1 page with problems"
        )
        self.assertIn("its state was lost", text)
        self.assertIn("Pages with problems: 1", text)
        counts = {Engine.BRAVE: 2, Engine.GOOGLE: 3}
        subject, text = mailer.compose(Mail.NEW, counts, 0, "x")
        self.assertEqual(subject, "5 submissions open")
        self.assertIn("Brave: 2 to submit\nGoogle: 3 not crawled yet", text)
        subject, _ = mailer.compose(Mail.REMINDER, {Engine.BRAVE: 1}, 0, "x")
        self.assertEqual(subject, "Reminder: 1 submission open")
        subject, _ = mailer.compose(Mail.NEW, {Engine.BRAVE: 0}, 2, "x")
        self.assertEqual(subject, "2 pages with problems")

    def install_sendmail(self, script):
        """A sendmail that stores what it gets. Returns the folder it writes to."""
        directory = tempfile.TemporaryDirectory()
        self.addCleanup(directory.cleanup)
        folder = Path(directory.name)
        program = folder / "sendmail"
        program.write_text(f'#!/bin/sh\ncd "{folder}"\n{script}\n')
        program.chmod(0o700)
        path = mock.patch.dict("os.environ", PATH=f"{folder}:{os.environ['PATH']}")
        path.start()
        self.addCleanup(path.stop)
        return folder

    def send(self, subject="Subject", text="text", name="Sender"):
        Mailer(name, "from@example.com", "to@example.com").send(subject, text)

    def test_mail_is_handed_to_sendmail(self):
        folder = self.install_sendmail("printf '%s\\n' \"$@\" > arguments; cat > mail")
        self.send(text="First line, café\n.\nafter a single dot")
        self.assertEqual(
            (folder / "arguments").read_text().split(),
            ["-i", "-f", "from@example.com", "--", "to@example.com"],
        )
        content = (folder / "mail").read_bytes()
        self.assertNotIn(b"\r", content)  # sendmail expects the line ends of the system
        message = email.message_from_bytes(content, policy=email.policy.default)
        self.assertEqual(
            (message["Subject"], message["From"], message["To"]),
            ("Subject", "Sender <from@example.com>", "to@example.com"),
        )
        self.assertTrue(message["Date"])
        self.assertRegex(message["Message-ID"], "@example.com>$")
        self.assertEqual(message["Auto-Submitted"], "auto-generated")
        self.assertEqual(
            message.get_content(), "First line, café\n.\nafter a single dot\n"
        )

    def test_name_of_the_sender_with_special_characters(self):
        folder = self.install_sendmail("cat > mail")
        for name in ("Müller, Search & Co.", 'The "List" <x@example.org>'):
            self.send(name=name)
            content = (folder / "mail").read_bytes()
            message = email.message_from_bytes(content, policy=email.policy.default)
            (sender,) = message["From"].addresses
            with self.subTest(name):
                self.assertEqual(
                    (sender.display_name, sender.addr_spec), (name, "from@example.com")
                )

    def test_refused_mail(self):
        self.install_sendmail("cat > /dev/null; exit 75")
        with self.assertRaises(MailError) as caught:
            self.send()
        self.assertEqual(
            str(caught.exception), "sending failed (sendmail exit code 75)"
        )

    def test_sendmail_that_does_not_read_the_mail(self):
        self.install_sendmail("exit 78")
        with self.assertRaisesRegex(MailError, "exit code 78"):
            self.send(text="x" * 1_000_000)

    def test_no_sendmail(self):
        with (
            mock.patch.dict("os.environ", PATH="/nonexistent"),
            self.assertRaisesRegex(MailError, "FileNotFoundError"),
        ):
            self.send()

    def test_sendmail_that_hangs(self):
        self.install_sendmail("exec sleep 10")
        with (
            mock.patch.object(mailer, "TIMEOUT_SECONDS", 0.1),
            self.assertRaisesRegex(MailError, "TimeoutExpired"),
        ):
            self.send()


if __name__ == "__main__":
    unittest.main()
