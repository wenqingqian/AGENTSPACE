"""Shared test helpers."""


class FakeClock:
    """Manually advanced clock for deterministic expiry tests."""

    def __init__(self, now=0.0):
        self.now = float(now)

    def __call__(self):
        return self.now

    def advance(self, seconds):
        self.now += seconds
