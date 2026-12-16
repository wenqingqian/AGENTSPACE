# taskqueue specification

`taskqueue` is a small durable job queue. Jobs are stored in a JSON document
inside a directory, survive process restarts, and are delivered at least once.
The package uses only the Python standard library and targets Python 3.8+.

This document is the source of truth for behavior. The visible tests exercise
only part of it.

## Time

The queue never reads the wall clock. Every queue receives a clock object and
asks it for the current time; all timestamps are float seconds on that clock.

`ManualClock(now=0.0)` is the deterministic clock used by tests:

- `clock.now()` returns the current value.
- `clock.advance(seconds)` moves time forward; a negative value raises
  `ValueError`.
- `clock.set(value)` jumps to an absolute value.

A queue created without a clock starts at `ManualClock(0.0)`.

## Jobs

A job carries a dictionary payload and has these fields:

| field              | type             | meaning                                            |
| ------------------ | ---------------- | -------------------------------------------------- |
| `id`               | str              | queue-assigned identifier                          |
| `payload`          | dict             | caller data, must be JSON serializable             |
| `priority`         | int              | larger values are served first                     |
| `idempotency_key`  | str or None      | deduplication key                                  |
| `attempts`         | int              | number of times the job has been claimed           |
| `state`            | str              | `pending`, `leased`, `completed` or `dead`         |
| `seq`              | int              | enqueue sequence, starts at 0 and grows by one     |
| `enqueued_at`      | float            | clock value at enqueue                             |
| `available_at`     | float            | earliest clock value at which the job may be claimed |
| `lease_expires_at` | float or None    | lease deadline while leased, otherwise `None`      |
| `completed_at`     | float or None    | clock value when the job completed                 |
| `dead_at`          | float or None    | clock value when the job was dead-lettered         |
| `last_error`       | str or None      | most recent failure message                        |
| `result`           | any              | value passed to `complete`, JSON serializable      |

`lease_expires_at` is `None` for every job that is not currently leased,
including completed and dead jobs.

The only legal state transitions are:

- `pending` -> `leased` (claim)
- `leased` -> `completed` (complete)
- `leased` -> `pending` (fail with attempts remaining, or release)
- `leased` -> `dead` (fail with no attempts remaining)
- `pending` -> `dead` (claim boundary, see below)
- expired `leased` -> `pending` or `dead` (recover)

## Constructor

```
Queue(directory=None, *, store=None, clock=None,
      lease_seconds=30.0, max_attempts=3, retry_policy=None)
```

- Pass exactly one of `directory` and `store`. `directory` creates a
  `taskqueue.storage.Store` for that directory.
- `lease_seconds` is positive.
- `max_attempts` is an integer >= 1 and is the maximum number of times a job
  may be claimed.
- `retry_policy` defaults to `RetryPolicy()`.

A queue keeps no mutable state of its own: every operation reads or writes the
store, so two queue objects over the same directory always agree.

## Enqueue

```
Queue.enqueue(payload, *, priority=0, idempotency_key=None, job_id=None) -> str
```

- `payload` must be a dict; `priority` must be an int (not a bool).
- Without `job_id`, the id is `"job-%06d" % seq`, using the persisted sequence
  counter. The counter starts at 0, so the first job is `job-000000` and the
  second is `job-000001`.
- `job_id` may be supplied explicitly; a duplicate explicit id raises
  `DuplicateJob`.
- The job starts `pending`, with `attempts == 0`, `enqueued_at ==
  available_at == clock.now()`, and `lease_expires_at is None`.
- Idempotency: when `idempotency_key` is not `None` and any existing job has
  the same key **in any state** (including `completed` and `dead`), enqueue
  returns that job's id and writes nothing. Only `None` keys skip
  deduplication.

## Claim

```
Queue.claim() -> Job | None
```

Claiming is atomic: concurrent claims through any queue/store objects over one
directory never hand out the same job twice. A single claim performs, in one
store transaction:

1. Dead-letter every `pending` job whose `attempts >= max_attempts`. Such a
   job gets `state == "dead"`, `dead_at == now`, `lease_expires_at == None`,
   and, if `last_error` is empty, `last_error == "max attempts reached"`.
   (This covers jobs returned to pending by `release` or an expired lease.)
2. Consider the remaining `pending` jobs with `available_at <= now`.
3. If none exist, return `None`.
4. Otherwise choose the candidate with the largest `priority`; ties go to the
   smallest `seq` (FIFO within a priority). Set `state == "leased"`,
   `attempts += 1`, `lease_expires_at == now + lease_seconds`, and return that
   job.

## Complete

```
Queue.complete(job_id, result=None) -> Job
```

Requires state `leased`; otherwise raises `InvalidState`. Sets `state ==
"completed"`, `completed_at == now`, `result == result`, and releases the
lease (`lease_expires_at == None`). A completed job is never delivered again.
Unknown ids raise `UnknownJob`.

## Fail and retry

```
Queue.fail(job_id, error) -> Job
```

Requires state `leased`; otherwise raises `InvalidState`. Sets `last_error ==
str(error)` and releases the lease. Then:

- if `attempts >= max_attempts`: `state == "dead"`, `dead_at == now`;
- otherwise: `state == "pending"` and
  `available_at == now + retry_policy.delay(attempts)`.

`RetryPolicy(base_delay=10.0, max_delay=300.0)` computes
`delay(attempts) = min(base_delay * 2 ** (attempts - 1), max_delay)`. Thus the
first failure (attempts == 1) waits exactly `base_delay`; the second waits
`2 * base_delay`; the result is capped at `max_delay`. `delay(0)` is `0.0`.

## Release

```
Queue.release(job_id) -> Job
```

Requires state `leased`; otherwise raises `InvalidState`. Returns the job to
`pending` with `available_at == now` and `lease_expires_at == None`. The
attempt count is unchanged.

## Recovery

```
Queue.recover() -> int
```

Reclaims leases that expired at or before `clock.now()`, which is what a
process does for jobs left in flight by a crash. For every `leased` job with
`lease_expires_at <= now`:

- if `attempts >= max_attempts`: `state == "dead"`, `dead_at == now`, keep the
  existing `last_error` or use `"max attempts reached"` when it is empty;
- otherwise: `state == "pending"`, `available_at == now`,
  `lease_expires_at == None`.

Payload, priority, idempotency key and attempt count are unchanged. Leases
whose deadline is in the future are left alone. Returns the number of leases
reclaimed. Expired jobs are never deleted.

## Introspection

- `Queue.get(job_id) -> Job | None`
- `Queue.jobs() -> list[Job]`, ordered by `seq`.
- `Queue.dead_letters() -> list[Job]`, the dead jobs in `seq` order.
- `Queue.stats() -> dict` with integer counters:

```
{"pending": ..., "leased": ..., "completed": ..., "dead": ..., "retries": ...}
```

`retries` counts repeat deliveries only: for every job it adds
`max(0, attempts - 1)`, so a job delivered once contributes zero and a job
delivered twice contributes one.

`Job` objects are snapshots; the fields listed above are public attributes.

## Worker

```
Worker(queue, handler=None)
Worker.run_once(handler=None) -> Job | None
```

One iteration: call `queue.recover()`, then `queue.claim()`. With no job,
return `None`. Otherwise call `handler(job)`:

- on success, `queue.complete(job.id, result)` and return the claimed job;
- on any exception, `queue.fail(job.id, "<ExceptionType>: <message>")`, do not
  re-raise, and return the claimed job.

## Lease helper

`taskqueue.lease.seconds_remaining(expires_at, now) -> float` returns the
remaining lease time in float seconds, `max(0.0, expires_at - now)`. `None`
means no lease and yields `0.0`.

`taskqueue.lease.deadline(now, lease_seconds)` returns `now + lease_seconds`,
and `taskqueue.lease.is_expired(expires_at, now)` is true exactly when
`expires_at is not None and expires_at <= now`.

## Storage

`Store(directory)` owns `<directory>/queue.json` and uses `<directory>/.queue.lock`
for mutual exclusion. A store instance must never cache the document: a read
observes the latest committed state, including writes made through a different
store instance. `Store.transaction()` is a context manager that holds the lock
from the read through the write and yields the mutable document
(`{"next_seq": int, "jobs": {job_id: job_dict}}`).

## Errors

- `TaskQueueError` is the base class.
- `UnknownJob`: unknown job id.
- `InvalidState`: operation not allowed in the job's current state.
- `DuplicateJob`: explicit job id already used.
