"""The metrics, taken from the state for every scrape."""

from collections.abc import Iterator
from pathlib import Path

from prometheus_client.core import GaugeMetricFamily
from prometheus_client.registry import Collector

from . import model
from .model import Engine
from .store import StateMissing, Store


class StateCollector(Collector):
    def __init__(self, state: Path):
        self._state = state

    def collect(self) -> Iterator[GaugeMetricFamily]:
        try:
            with Store.open(self._state) as store:
                pages, last_run = store.pages(), store.last_run()
                done = {engine: store.done(engine) for engine in Engine}
        except StateMissing:
            return  # nothing to report yet, a failing job raises the alarm
        open_entries = GaugeMetricFamily(
            "search_submission_open_entries",
            "Pages whose current version the engine lacks.",
            labels=["engine"],
        )
        for engine in Engine:
            count = len(model.open_pages(pages, done[engine]))
            open_entries.add_metric([engine], count)
        yield open_entries
        if last_run is not None:
            yield GaugeMetricFamily(
                "search_submission_last_run_timestamp_seconds",
                "End of the last run.",
                value=last_run.finished_at / 1000,
            )
