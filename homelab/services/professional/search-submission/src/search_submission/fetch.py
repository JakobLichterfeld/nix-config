"""The only way out to the network for HTTP.

Bing wants its key in the URL, and the libraries repeat the URL in their errors and log lines.
So no error leaves this module with the original text, and the original exception is not chained
either: `FetchError` names the kind of failure and nothing else.
"""

import logging
from collections.abc import Mapping
from dataclasses import dataclass
from http.cookiejar import DefaultCookiePolicy

import requests
from requests.adapters import HTTPAdapter
from urllib3.util import Retry

TIMEOUT_SECONDS = 30
MAX_BYTES = 20 * 1024 * 1024
CHUNK_BYTES = 64 * 1024
USER_AGENT = "search-submission"

RETRIES = Retry(
    total=2,
    backoff_factor=5,  # waits 0 and 10 seconds
    allowed_methods=None,  # all of them: every request of this program is safe to repeat
    status_forcelist=(429, 500, 502, 503, 504),
    raise_on_status=False,  # the last answer is an answer
    respect_retry_after_header=False,  # may ask for hours, the next run comes earlier
)

# urllib3 logs a warning with the URL when it repeats a request.
logging.getLogger("urllib3").setLevel(logging.CRITICAL)


class FetchError(Exception):
    """No usable answer. The message is safe to log and to show."""


@dataclass(frozen=True)
class Response:
    status: int
    headers: Mapping[str, str]  # names in lower case
    body: bytes


def _kind(error: Exception) -> str:
    """What went wrong, without the text. requests wraps the more exact error of urllib3."""
    cause = getattr(error.args[0], "reason", None) if error.args else None
    return type(cause if isinstance(cause, Exception) else error).__name__


class Fetcher:
    def __init__(self):
        self.session = requests.Session()
        self.session.headers["User-Agent"] = USER_AGENT
        # The requests carry credentials, so the environment has no say (proxies, .netrc).
        self.session.trust_env = False
        # Every request is the first visit, whatever the site wants to remember.
        self.session.cookies.set_policy(DefaultCookiePolicy(allowed_domains=[]))
        for scheme in ("https://", "http://"):
            self.session.mount(scheme, HTTPAdapter(max_retries=RETRIES))

    def request(
        self,
        method: str,
        url: str,
        *,
        headers: Mapping[str, str] | None = None,
        body: bytes | None = None,
    ) -> Response:
        """Sends a request that is safe to repeat and retries it on a passing failure.

        Redirects are not followed, they are an answer here: they tell a moved page from an
        existing one.
        """
        try:
            with self.session.request(
                method,
                url,
                headers=headers,
                data=body,
                timeout=TIMEOUT_SECONDS,
                allow_redirects=False,
                stream=True,
            ) as answer:
                content = bytearray()
                for chunk in answer.iter_content(CHUNK_BYTES):
                    content += chunk
                    if len(content) > MAX_BYTES:
                        raise FetchError("answer too large")
        except (requests.RequestException, ValueError) as error:
            raise FetchError(f"no answer ({_kind(error)})") from None
        names = {name.lower(): value for name, value in answer.headers.items()}
        return Response(answer.status_code, names, bytes(content))
