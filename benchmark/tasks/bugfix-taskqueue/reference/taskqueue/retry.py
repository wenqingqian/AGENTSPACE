"""Retry pacing for failed jobs."""


class RetryPolicy:
    """Exponential backoff with a hard ceiling.

    ``delay(attempts)`` takes the number of attempts already made, so the
    first failure is attempt number one and waits ``base_delay`` seconds:
    ``min(base_delay * 2 ** (attempts - 1), max_delay)``.
    """

    def __init__(self, base_delay=10.0, max_delay=300.0):
        if base_delay <= 0:
            raise ValueError("base_delay must be positive")
        if max_delay < base_delay:
            raise ValueError("max_delay must be at least base_delay")
        self.base_delay = float(base_delay)
        self.max_delay = float(max_delay)

    def delay(self, attempts):
        if attempts < 1:
            return 0.0
        exponent = attempts - 1
        if exponent >= 64:
            return self.max_delay
        return min(self.base_delay * (2 ** exponent), self.max_delay)
