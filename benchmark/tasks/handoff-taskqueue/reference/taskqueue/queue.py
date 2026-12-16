"""Durable job queue semantics.

Every queue object is a thin layer over :class:`taskqueue.storage.Store`; it
keeps no mutable state of its own, so several queues may share one directory.
All timestamps come from an injected clock (see :class:`ManualClock`).
"""

from . import lease
from .retry import RetryPolicy
from .storage import Store

PENDING = "pending"
LEASED = "leased"
COMPLETED = "completed"
DEAD = "dead"
STATES = (PENDING, LEASED, COMPLETED, DEAD)


class TaskQueueError(Exception):
    """Base class for queue errors."""


class UnknownJob(TaskQueueError):
    """The requested job id does not exist."""


class InvalidState(TaskQueueError):
    """The job is not in the state the operation requires."""


class DuplicateJob(TaskQueueError):
    """An explicit job id is already in use."""


class ManualClock:
    """A clock advanced explicitly by the caller.

    Using it keeps queue behavior independent of the wall clock and of
    sleeping, which is what tests and simulations need.
    """

    def __init__(self, now=0.0):
        self._now = float(now)

    def now(self):
        return self._now

    def advance(self, seconds):
        if seconds < 0:
            raise ValueError("time cannot move backwards")
        self._now += float(seconds)

    def set(self, value):
        self._now = float(value)


class Job:
    """An immutable snapshot of one job record."""

    __slots__ = (
        "id",
        "payload",
        "priority",
        "idempotency_key",
        "attempts",
        "state",
        "seq",
        "enqueued_at",
        "available_at",
        "lease_expires_at",
        "completed_at",
        "dead_at",
        "last_error",
        "result",
    )

    def __init__(
        self,
        id,
        payload,
        priority,
        idempotency_key,
        attempts,
        state,
        seq,
        enqueued_at,
        available_at,
        lease_expires_at=None,
        completed_at=None,
        dead_at=None,
        last_error=None,
        result=None,
    ):
        self.id = id
        self.payload = payload
        self.priority = priority
        self.idempotency_key = idempotency_key
        self.attempts = attempts
        self.state = state
        self.seq = seq
        self.enqueued_at = enqueued_at
        self.available_at = available_at
        self.lease_expires_at = lease_expires_at
        self.completed_at = completed_at
        self.dead_at = dead_at
        self.last_error = last_error
        self.result = result

    @classmethod
    def from_dict(cls, raw):
        return cls(
            id=raw["id"],
            payload=raw["payload"],
            priority=raw["priority"],
            idempotency_key=raw.get("idempotency_key"),
            attempts=raw["attempts"],
            state=raw["state"],
            seq=raw["seq"],
            enqueued_at=raw["enqueued_at"],
            available_at=raw["available_at"],
            lease_expires_at=raw.get("lease_expires_at"),
            completed_at=raw.get("completed_at"),
            dead_at=raw.get("dead_at"),
            last_error=raw.get("last_error"),
            result=raw.get("result"),
        )

    def to_dict(self):
        return {
            "id": self.id,
            "payload": self.payload,
            "priority": self.priority,
            "idempotency_key": self.idempotency_key,
            "attempts": self.attempts,
            "state": self.state,
            "seq": self.seq,
            "enqueued_at": self.enqueued_at,
            "available_at": self.available_at,
            "lease_expires_at": self.lease_expires_at,
            "completed_at": self.completed_at,
            "dead_at": self.dead_at,
            "last_error": self.last_error,
            "result": self.result,
        }

    def __repr__(self):
        return "Job(id=%r, state=%r, attempts=%r)" % (
            self.id,
            self.state,
            self.attempts,
        )


class Queue:
    """A durable at-least-once job queue."""

    def __init__(
        self,
        directory=None,
        *,
        store=None,
        clock=None,
        lease_seconds=30.0,
        max_attempts=3,
        retry_policy=None
    ):
        if store is None:
            if directory is None:
                raise ValueError("pass either directory or store")
            store = Store(directory)
        elif directory is not None:
            raise ValueError("pass either directory or store, not both")
        if lease_seconds <= 0:
            raise ValueError("lease_seconds must be positive")
        if isinstance(max_attempts, bool) or int(max_attempts) != max_attempts:
            raise ValueError("max_attempts must be an integer")
        if max_attempts < 1:
            raise ValueError("max_attempts must be at least one")
        self.store = store
        self.clock = clock if clock is not None else ManualClock()
        self.lease_seconds = float(lease_seconds)
        self.max_attempts = int(max_attempts)
        self.retry_policy = retry_policy if retry_policy is not None else RetryPolicy()

    def _require(self, data, job_id):
        raw = data["jobs"].get(job_id)
        if raw is None:
            raise UnknownJob("no such job: %s" % (job_id,))
        return raw

    def enqueue(self, payload, *, priority=0, idempotency_key=None, job_id=None):
        """Add a job and return its id.

        A non-null idempotency key is unique across every job state: when a
        job with that key already exists, its id is returned and nothing is
        written.
        """
        if not isinstance(payload, dict):
            raise TypeError("payload must be a dict")
        if isinstance(priority, bool) or not isinstance(priority, int):
            raise TypeError("priority must be an integer")
        if idempotency_key is not None and not isinstance(idempotency_key, str):
            raise TypeError("idempotency_key must be a string or None")

        now = self.clock.now()
        with self.store.transaction() as data:
            if idempotency_key is not None:
                for raw in data["jobs"].values():
                    if raw.get("idempotency_key") == idempotency_key:
                        return raw["id"]
            seq = data["next_seq"]
            if job_id is None:
                job_id = "job-%06d" % seq
            elif not isinstance(job_id, str) or not job_id:
                raise ValueError("job_id must be a non-empty string")
            elif job_id in data["jobs"]:
                raise DuplicateJob("job id already exists: %s" % (job_id,))
            data["next_seq"] = seq + 1
            data["jobs"][job_id] = Job(
                id=job_id,
                payload=payload,
                priority=priority,
                idempotency_key=idempotency_key,
                attempts=0,
                state=PENDING,
                seq=seq,
                enqueued_at=now,
                available_at=now,
            ).to_dict()
        return job_id

    def claim(self):
        """Lease the next runnable job, or return ``None``.

        Runnable means: state ``pending`` and ``available_at <= now``. The
        winner is the highest priority, with the lowest sequence number
        breaking ties (FIFO). Claiming increments ``attempts``. A pending job
        whose attempts already reached the maximum is dead-lettered instead
        of delivered again.
        """
        now = self.clock.now()
        with self.store.transaction() as data:
            for raw in data["jobs"].values():
                if raw["state"] == PENDING and raw["attempts"] >= self.max_attempts:
                    raw["state"] = DEAD
                    raw["dead_at"] = now
                    raw["lease_expires_at"] = None
                    if not raw.get("last_error"):
                        raw["last_error"] = "max attempts reached"
            candidates = [
                raw
                for raw in data["jobs"].values()
                if raw["state"] == PENDING and raw["available_at"] <= now
            ]
            if not candidates:
                return None
            chosen = min(candidates, key=lambda raw: (-raw["priority"], raw["seq"]))
            chosen["state"] = LEASED
            chosen["attempts"] += 1
            chosen["lease_expires_at"] = lease.deadline(now, self.lease_seconds)
            return Job.from_dict(chosen)

    def complete(self, job_id, result=None):
        """Finish a leased job successfully and release its lease."""
        now = self.clock.now()
        with self.store.transaction() as data:
            raw = self._require(data, job_id)
            if raw["state"] != LEASED:
                raise InvalidState(
                    "job %s is %s, not leased" % (job_id, raw["state"])
                )
            raw["state"] = COMPLETED
            raw["completed_at"] = now
            raw["result"] = result
            raw["lease_expires_at"] = None
            return Job.from_dict(raw)

    def fail(self, job_id, error):
        """Record a failed attempt.

        The job waits for the retry policy's delay after this attempt, unless
        the attempt count has reached ``max_attempts``: then the job moves to
        the dead-letter state.
        """
        now = self.clock.now()
        with self.store.transaction() as data:
            raw = self._require(data, job_id)
            if raw["state"] != LEASED:
                raise InvalidState(
                    "job %s is %s, not leased" % (job_id, raw["state"])
                )
            raw["last_error"] = str(error)
            raw["lease_expires_at"] = None
            if raw["attempts"] >= self.max_attempts:
                raw["state"] = DEAD
                raw["dead_at"] = now
            else:
                raw["state"] = PENDING
                raw["available_at"] = now + self.retry_policy.delay(raw["attempts"])
            return Job.from_dict(raw)

    def release(self, job_id):
        """Return a leased job to the pending state without consuming an attempt.

        The job becomes runnable immediately. Its attempt count is unchanged.
        """
        now = self.clock.now()
        with self.store.transaction() as data:
            raw = self._require(data, job_id)
            if raw["state"] != LEASED:
                raise InvalidState(
                    "job %s is %s, not leased" % (job_id, raw["state"])
                )
            raw["state"] = PENDING
            raw["available_at"] = now
            raw["lease_expires_at"] = None
            return Job.from_dict(raw)

    def recover(self):
        """Reclaim leases that expired, for example after a worker crash.

        Every leased job whose deadline is at or before the current time
        becomes pending and runnable immediately, keeping its payload,
        priority, idempotency key and attempt count. A job whose attempts are
        already exhausted is dead-lettered instead. Returns the number of
        leases reclaimed.
        """
        now = self.clock.now()
        recovered = 0
        with self.store.transaction() as data:
            for raw in data["jobs"].values():
                if raw["state"] != LEASED:
                    continue
                deadline = raw.get("lease_expires_at")
                if deadline is None or deadline > now:
                    continue
                recovered += 1
                raw["lease_expires_at"] = None
                if raw["attempts"] >= self.max_attempts:
                    raw["state"] = DEAD
                    raw["dead_at"] = now
                    if not raw.get("last_error"):
                        raw["last_error"] = "max attempts reached"
                else:
                    raw["state"] = PENDING
                    raw["available_at"] = now
        return recovered

    def get(self, job_id):
        """Return a snapshot of one job, or ``None``."""
        raw = self.store.read()["jobs"].get(job_id)
        if raw is None:
            return None
        return Job.from_dict(raw)

    def jobs(self):
        """Return every job in enqueue order."""
        raw_jobs = self.store.read()["jobs"].values()
        jobs = [Job.from_dict(raw) for raw in raw_jobs]
        return sorted(jobs, key=lambda job: job.seq)

    def dead_letters(self):
        """Return the dead-lettered jobs in enqueue order."""
        return [job for job in self.jobs() if job.state == DEAD]

    def stats(self):
        """Return counters describing the queue.

        ``retries`` is the number of repeat deliveries: the sum, over all
        jobs, of ``max(0, attempts - 1)``.
        """
        raw_jobs = self.store.read()["jobs"].values()
        counts = {state: 0 for state in STATES}
        retries = 0
        for raw in raw_jobs:
            counts[raw["state"]] += 1
            attempts = int(raw.get("attempts", 0))
            if attempts > 1:
                retries += attempts - 1
        return {
            "pending": counts[PENDING],
            "leased": counts[LEASED],
            "completed": counts[COMPLETED],
            "dead": counts[DEAD],
            "retries": retries,
            "total": sum(counts.values()),
        }
