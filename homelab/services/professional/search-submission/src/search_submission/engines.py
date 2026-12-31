"""Clients for the APIs of Bing and Google.

Brave has no API, its entries are closed in the web list only.
"""

import json
import re
from collections.abc import Callable, Sequence
from datetime import datetime
from functools import cached_property
from pathlib import Path
from urllib.parse import quote, urlsplit

import requests
from google.auth.exceptions import GoogleAuthError, TransportError
from google.auth.transport.requests import Request
from google.oauth2.service_account import Credentials

from .fetch import Fetcher, FetchError, Response
from .model import Inspection

BING_API = "https://ssl.bing.com/webmaster/api.svc/json"
BING_MAX_URLS = 500
# https://learn.microsoft.com/dotnet/api/microsoft.bing.webmaster.api.interfaces.apierrorcode
BING_ERRORS = {
    3: "invalid key",
    4: "quota exceeded",
    5: "quota exceeded",
    6: "account blocked",
    7: "invalid URL",
    8: "invalid parameter",
    13: "not allowed",
    14: "key has no access to the site",
}

GOOGLE_SCOPE = "https://www.googleapis.com/auth/webmasters"
GOOGLE_SITES_API = "https://www.googleapis.com/webmasters/v3/sites"
GOOGLE_INSPECT_API = (
    "https://searchconsole.googleapis.com/v1/urlInspection/index:inspect"
)
GOOGLE_LINK_PREFIX = "https://search.google.com/search-console/"
GOOGLE_DOMAIN_PREFIX = "sc-domain:"
# https://support.google.com/webmasters/answer/7687615, others must not submit a sitemap
GOOGLE_SUFFICIENT_LEVELS = ("siteOwner", "siteFullUser")


class EngineError(Exception):
    """A search engine did not accept something. The message is safe to log and to show."""


class AccessError(EngineError):
    """The engine refuses every request of this run, further ones are pointless."""


def _json_object(response: Response) -> dict:
    try:
        data = json.loads(response.body)
    except ValueError:
        return {}
    return data if isinstance(data, dict) else {}


def read_secret(path: Path, name: str) -> str:
    try:
        return path.read_text().strip()
    except (OSError, ValueError):
        raise AccessError(f"{name} is missing or not readable") from None


class Bing:
    def __init__(self, fetcher: Fetcher, site_url: str, key: str):
        # The key becomes part of a URL. Anything but the plain characters of a real key is a
        # mistake in the secret file, and would otherwise surface in the middle of a request.
        if not re.fullmatch(r"[0-9A-Za-z]+", key):
            raise AccessError("API key has an invalid format")
        self._fetcher = fetcher
        self._site = site_url.rstrip("/")  # the spelling of the Bing documentation
        self._key = key

    def submit_urls(self, urls: Sequence[str]) -> None:
        if len(urls) > BING_MAX_URLS:
            raise EngineError(f"{len(urls)} URLs due, {BING_MAX_URLS} allowed")
        self._call("SubmitUrlBatch", {"siteUrl": self._site, "urlList": list(urls)})

    def submit_sitemap(self, url: str) -> None:
        self._call("SubmitFeed", {"siteUrl": self._site, "feedUrl": url})

    def _call(self, method: str, payload: dict) -> None:
        try:
            response = self._fetcher.request(
                "POST",
                f"{BING_API}/{method}?apikey={self._key}",
                headers={"Content-Type": "application/json; charset=utf-8"},
                body=json.dumps(payload).encode(),
            )
        except FetchError as error:
            raise EngineError(f"{method}: {error}") from None
        data = _json_object(response)
        if response.status == 200 and data == {"d": None}:
            return
        # Only the numeric code: the text comes from outside and could repeat the request.
        code = data.get("ErrorCode")
        reason = BING_ERRORS.get(code) if type(code) is int else None
        detail = f"HTTP {response.status}"
        if type(code) is int:
            detail += f", error code {code}"
        raise EngineError(f"{method}: {reason or 'unexpected answer'} ({detail})")


def service_account_token(session: requests.Session, path: Path) -> Callable[[], str]:
    """Returns a function that provides a valid access token of the Google service account."""
    try:
        credentials = Credentials.from_service_account_file(path, scopes=[GOOGLE_SCOPE])
    except OSError:
        raise AccessError("service account key is missing or not readable") from None
    except (AttributeError, ValueError, GoogleAuthError):
        # AttributeError if the file is valid JSON, but no object
        raise AccessError("service account key has an invalid format") from None
    request = Request(session)

    def token() -> str:
        if not credentials.valid:
            try:
                credentials.refresh(request)
            except TransportError:
                raise AccessError("login: no answer") from None
            except GoogleAuthError:
                raise AccessError("login with the service account refused") from None
        return credentials.token

    return token


class Google:
    def __init__(self, fetcher: Fetcher, site_url: str, token: Callable[[], str]):
        self._fetcher = fetcher
        self._site_url = site_url
        self._token = token

    @cached_property
    def _property(self) -> str:
        """The name of a property with the website that the service account may use.

        Google knows it, so it is not configured: it is the address of the website or, for a
        domain property, `sc-domain:` and the domain. No request works without it, so every
        failure is an AccessError.
        """
        try:
            response = self._call("properties", "GET", GOOGLE_SITES_API, None)
        except EngineError as error:
            raise AccessError(str(error)) from None
        # The list is left out of the answer if there is no property.
        entries = _json_object(response).get("siteEntry", [])
        if not isinstance(entries, list):
            raise AccessError("properties: unexpected answer")
        levels = {
            entry["siteUrl"]: entry.get("permissionLevel")
            for entry in entries
            if isinstance(entry, dict)
            and isinstance(entry.get("siteUrl"), str)
            and _contains_site(entry["siteUrl"], self._site_url)
        }
        if not levels:
            raise AccessError(
                "properties: none of the service account contains the website"
            )
        for name, level in levels.items():
            if level in GOOGLE_SUFFICIENT_LEVELS:
                return name
        raise AccessError(
            "properties: the service account is neither owner nor user with full permission"
        )

    def submit_sitemap(self, url: str) -> None:
        site, feed = quote(self._property, safe=""), quote(url, safe="")
        self._call("sitemap", "PUT", f"{GOOGLE_SITES_API}/{site}/sitemaps/{feed}", None)

    def inspect(self, url: str) -> Inspection:
        response = self._call(
            "URL inspection",
            "POST",
            GOOGLE_INSPECT_API,
            {"inspectionUrl": url, "siteUrl": self._property, "languageCode": "en-US"},
        )
        result = _json_object(response).get("inspectionResult")
        status = result.get("indexStatusResult") if isinstance(result, dict) else None
        if not isinstance(status, dict):
            raise EngineError("URL inspection: unexpected answer")
        link = result.get("inspectionResultLink")
        return Inspection(
            last_crawl=_milliseconds(status.get("lastCrawlTime")),
            fetched=status.get("pageFetchState") == "SUCCESSFUL",
            coverage=str(status.get("coverageState") or ""),
            # It ends up as a link in the web list, so only the expected target is accepted.
            link=link
            if isinstance(link, str) and link.startswith(GOOGLE_LINK_PREFIX)
            else None,
        )

    def _call(self, name: str, method: str, url: str, payload: dict | None) -> Response:
        headers = {"Authorization": f"Bearer {self._token()}"}
        body = b"" if payload is None else json.dumps(payload).encode()
        if payload is not None:
            headers["Content-Type"] = "application/json"
        try:
            response = self._fetcher.request(method, url, headers=headers, body=body)
        except FetchError as error:
            raise EngineError(f"{name}: {error}") from None
        if 200 <= response.status < 300:
            return response
        if response.status == 401:
            raise AccessError(f"{name}: login refused (HTTP 401)")
        if response.status == 403:
            raise AccessError(
                f"{name}: no access (HTTP 403). The Search Console API has to be enabled in the"
                " project of the service account"
            )
        if response.status == 429:
            raise AccessError(f"{name}: quota exceeded (HTTP 429)")
        raise EngineError(f"{name}: unexpected answer (HTTP {response.status})")


def _contains_site(name: str, site_url: str) -> bool:
    """Whether the property is the one of the website or of a domain it belongs to."""
    if not name.startswith(GOOGLE_DOMAIN_PREFIX):
        return name == site_url
    domain = name.removeprefix(GOOGLE_DOMAIN_PREFIX)
    return f".{urlsplit(site_url).hostname}".endswith(f".{domain}")


def _milliseconds(timestamp: object) -> int | None:
    if not isinstance(timestamp, str):
        return None
    try:
        return int(datetime.fromisoformat(timestamp).timestamp() * 1000)
    except ValueError:
        raise EngineError("URL inspection: unreadable time of the last crawl") from None
