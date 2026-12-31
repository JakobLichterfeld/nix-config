import unittest
from datetime import UTC, datetime
from zoneinfo import ZoneInfo

from search_submission import times

from .fakes import DAY, HOUR, NOON

BERLIN = ZoneInfo("Europe/Berlin")


class TimesTest(unittest.TestCase):
    def test_distances(self):
        for distance, expected in (
            (-HOUR, "just now"),
            (0, "just now"),
            (59_999, "just now"),
            (60_000, "1 min ago"),
            (HOUR - 1, "59 min ago"),
            (HOUR, "1 h ago"),
            (DAY - 1, "23 h ago"),
            (DAY, "1 day ago"),
            (2 * DAY, "2 days ago"),
            (60 * DAY - 1, "59 days ago"),
            (60 * DAY, "2 months ago"),
            (90 * DAY, "3 months ago"),
        ):
            self.assertEqual(times.ago(NOON - distance, NOON), expected)

    def test_next_run(self):
        for moment, expected in (
            ((2026, 1, 5, 12, 0), "18:00"),
            ((2026, 1, 5, 11, 0), "18:00"),  # exactly 12:00 local time
            ((2026, 1, 5, 22, 59), "00:00"),
            ((2026, 1, 5, 23, 1), "06:00"),
            ((2026, 3, 29, 0, 30), "06:00"),  # the night the clocks go forward
            ((2026, 10, 25, 0, 30), "06:00"),  # and back
        ):
            with self.subTest(moment):
                now = int(datetime(*moment, tzinfo=UTC).timestamp() * 1000)
                self.assertEqual(times.next_run(now, 6, BERLIN), expected)


if __name__ == "__main__":
    unittest.main()
