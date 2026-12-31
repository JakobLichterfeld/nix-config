"""How the web list writes times. All moments are milliseconds since the epoch."""

from datetime import datetime, tzinfo


def ago(moment: int, now: int) -> str:
    """A rough distance."""
    minutes = max(0, now - moment) // 60_000
    hours, days = minutes // 60, minutes // 1440
    if minutes < 1:
        return "just now"
    if minutes < 60:
        return f"{minutes} min ago"
    if hours < 24:
        return f"{hours} h ago"
    if days == 1:
        return "1 day ago"
    if days < 60:
        return f"{days} days ago"
    return f"{days // 30} months ago"


def local(moment: int, timezone: tzinfo) -> datetime:
    return datetime.fromtimestamp(moment / 1000, timezone)


def next_run(now: int, interval_hours: int, timezone: tzinfo) -> str:
    """The timer fires at every multiple of the interval, counted from midnight."""
    passed = local(now, timezone).hour // interval_hours
    return f"{(passed + 1) * interval_hours % 24:02}:00"
