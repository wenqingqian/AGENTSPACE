"""A minimal worker loop on top of :class:`taskqueue.queue.Queue`."""


class Worker:
    """Claims one job per ``run_once`` call and records its outcome."""

    def __init__(self, queue, handler=None):
        self.queue = queue
        self.handler = handler

    def run_once(self, handler=None):
        """Recover expired leases, claim a job, invoke the handler, record.

        Returns the claimed job, or ``None`` when nothing is runnable. A
        handler exception is recorded with :meth:`Queue.fail`; the exception
        is not re-raised to the worker loop.
        """
        handler = handler if handler is not None else self.handler
        if handler is None:
            raise ValueError("no handler configured")
        self.queue.recover()
        job = self.queue.claim()
        if job is None:
            return None
        try:
            result = handler(job)
        except Exception as exc:  # noqa: BLE001 - failure is part of the contract
            self.queue.fail(job.id, "%s: %s" % (type(exc).__name__, exc))
            return job
        self.queue.complete(job.id, result)
        return job
