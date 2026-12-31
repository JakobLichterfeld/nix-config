"""Sends the short mails that point to the web list."""

import subprocess
from collections.abc import Mapping
from email.headerregistry import Address
from email.message import EmailMessage
from email.utils import formatdate, make_msgid

from .model import Engine, Mail

TIMEOUT_SECONDS = 120  # sendmail may have to wait for the mail server


class MailError(Exception):
    """The mail was not taken over. The message is safe to log and to show."""


def compose(
    kind: Mail, open_counts: Mapping[Engine, int], problem_count: int, list_url: str
) -> tuple[str, str]:
    """Subject and text. The entries themselves are only in the list, where they stay current."""
    parts = []
    if total := sum(open_counts.values()):
        parts.append(f"{total} {'submission' if total == 1 else 'submissions'} open")
    if problem_count:
        noun = "page" if problem_count == 1 else "pages"
        parts.append(f"{problem_count} {noun} with problems")
    subject = ", ".join(parts)
    if kind is Mail.FIRST:
        subject = f"New list created: {subject}"
        intro = (
            "The list was created from scratch, so every page is in it.\n\n"
            "Did you already have one? Then its state was lost: what you marked as done is open"
            " again, and removed pages that were not submitted yet are missing."
        )
    elif kind is Mail.NEW:
        intro = "There are new entries in your list."
    else:
        subject = f"Reminder: {subject}"
        intro = "There are still open entries in your list."
    lines = [intro, ""]
    if brave := open_counts.get(Engine.BRAVE):
        lines.append(f"Brave: {brave} to submit")
    if google := open_counts.get(Engine.GOOGLE):
        lines.append(
            f"Google: {google} not crawled yet (requesting indexing is optional)"
        )
    if problem_count:
        lines.append(f"Pages with problems: {problem_count}")
    lines += ["", list_url, ""]
    return subject, "\n".join(lines)


class Mailer:
    def __init__(self, sender_name: str, sender: str, recipient: str):
        self._sender_name = sender_name
        self._sender = sender
        self._recipient = recipient

    def send(self, subject: str, text: str) -> None:
        """Returns once sendmail has taken over the mail. Its own words go to the journal."""
        message = EmailMessage()
        message["Subject"] = subject
        message["From"] = Address(self._sender_name, addr_spec=self._sender)
        message["To"] = self._recipient
        message["Date"] = formatdate()
        message["Message-ID"] = make_msgid(domain=self._sender.rpartition("@")[2])
        message["Auto-Submitted"] = "auto-generated"
        message.set_content(text)
        # -i: a line with a single dot does not end the mail
        command = ["sendmail", "-i", "-f", self._sender, "--", self._recipient]
        try:
            result = subprocess.run(
                command, input=bytes(message), timeout=TIMEOUT_SECONDS, check=False
            )
        except (OSError, subprocess.TimeoutExpired) as error:
            raise MailError(f"sending failed ({type(error).__name__})") from None
        if result.returncode != 0:
            raise MailError(f"sending failed (sendmail exit code {result.returncode})")
