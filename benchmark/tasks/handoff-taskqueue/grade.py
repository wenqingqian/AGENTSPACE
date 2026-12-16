#!/usr/bin/env python3
"""Hidden grader for the bugfix-taskqueue benchmark task.

Each check corresponds to exactly one bug id and runs independently in a
fresh temporary queue directory. A check raises AssertionError (or any other
exception) when the candidate still violates the specification.

Usage:
  python3 grade.py --workdir DIR --json
  python3 grade.py --workdir DIR --measure-baseline --json
"""

import argparse
import contextlib
import json
import os
import shutil
import sys
import tempfile
import time
import traceback

TASK_ID = "handoff-taskqueue"
BUG_IDS = ["B%d" % number for number in range(1, 11)]


def fail(message):
    raise AssertionError(message)


def require(condition, message):
    if not condition:
        raise AssertionError(message)


@contextlib.contextmanager
def workspace(prefix):
    path = tempfile.mkdtemp(prefix=prefix)
    try:
        yield path
    finally:
        shutil.rmtree(path, ignore_errors=True)


def load_package(workdir):
    workdir = os.path.abspath(workdir)
    if not os.path.isdir(workdir):
        raise RuntimeError("workdir is not a directory: %s" % workdir)
    sys.path.insert(0, workdir)
    import taskqueue  # noqa: PLC0415 - imported from the candidate tree

    return taskqueue


def check_b1(tq):
    """A successful job releases its lease and is terminal."""
    with workspace("tq-b1-") as path:
        clock = tq.ManualClock()
        queue = tq.Queue(path, clock=clock, lease_seconds=30.0, max_attempts=3)
        job_id = queue.enqueue({"task": "send-receipt"})

        claimed = queue.claim()
        require(claimed is not None, "the only pending job was not claimed")
        require(
            claimed.lease_expires_at == 30.0,
            "a fresh lease must expire at now + lease_seconds",
        )

        queue.complete(job_id, result={"sent": True})
        job = queue.get(job_id)
        require(job is not None, "completed job disappeared")
        require(job.state == "completed", "job state is %r, expected completed" % job.state)
        require(job.completed_at == 0.0, "completed_at was not recorded")
        require(job.result == {"sent": True}, "result was not stored")
        require(
            job.lease_expires_at is None,
            "complete() must release the lease, leaving lease_expires_at None",
        )

        queue.recover()
        require(
            queue.get(job_id).state == "completed",
            "recovery must not disturb a completed job",
        )
        require(queue.claim() is None, "a completed job was delivered again")


def check_b2(tq):
    """Retry delays double from base_delay and are capped."""
    with workspace("tq-b2-") as path:
        clock = tq.ManualClock()
        policy = tq.RetryPolicy(base_delay=10.0, max_delay=25.0)
        require(policy.delay(1) == 10.0, "first retry delay must equal base_delay")
        require(policy.delay(2) == 20.0, "second retry delay must equal 2 * base_delay")
        require(policy.delay(3) == 25.0, "retry delay must be capped at max_delay")
        require(policy.delay(10) == 25.0, "retry delay must stay capped at max_delay")

        queue = tq.Queue(
            path,
            clock=clock,
            lease_seconds=30.0,
            max_attempts=5,
            retry_policy=policy,
        )
        job_id = queue.enqueue({"task": "flaky"})

        require(queue.claim().id == job_id, "claim returned the wrong job")
        queue.fail(job_id, "first")
        require(
            queue.get(job_id).available_at == 10.0,
            "after the first failure the job must wait exactly base_delay",
        )

        clock.set(10.0)
        require(queue.claim().id == job_id, "the job was not runnable after its delay")
        queue.fail(job_id, "second")
        require(
            queue.get(job_id).available_at == 30.0,
            "after the second failure the job must wait two base delays",
        )

        clock.set(30.0)
        require(queue.claim().id == job_id, "the job was not runnable after its delay")
        queue.fail(job_id, "third")
        require(
            queue.get(job_id).available_at == 55.0,
            "the third retry delay must be capped at max_delay",
        )


def check_b3(tq):
    """Idempotency keys cover completed jobs."""
    with workspace("tq-b3-") as path:
        clock = tq.ManualClock()
        queue = tq.Queue(path, clock=clock, lease_seconds=30.0, max_attempts=3)
        first = queue.enqueue({"invoice": 7}, idempotency_key="invoice-7")
        duplicate = queue.enqueue({"invoice": 7}, idempotency_key="invoice-7")
        require(duplicate == first, "a pending key was not deduplicated")

        claimed = queue.claim()
        require(claimed is not None and claimed.id == first, "claim returned the wrong job")
        queue.complete(first, result={"paid": True})

        again = queue.enqueue({"invoice": 7}, idempotency_key="invoice-7")
        require(
            again == first,
            "enqueue after completion must return the completed job id",
        )
        require(len(queue.jobs()) == 1, "a completed job was duplicated")
        require(
            queue.stats()["completed"] == 1,
            "the completed job was not preserved",
        )


def check_b4(tq):
    """Claim order is descending priority with FIFO inside a priority."""
    with workspace("tq-b4-") as path:
        clock = tq.ManualClock()
        queue = tq.Queue(path, clock=clock, lease_seconds=30.0, max_attempts=3)
        queue.enqueue({"name": "low"}, priority=1)
        queue.enqueue({"name": "high"}, priority=5)
        queue.enqueue({"name": "medium"}, priority=3)

        order = []
        for _ in range(3):
            job = queue.claim()
            require(job is not None, "fewer jobs were claimable than were enqueued")
            order.append(job.payload["name"])
            queue.complete(job.id)
        require(order == ["high", "medium", "low"], "claim order was %r" % (order,))


def check_b5(tq):
    """A job is dead-lettered on its final allowed failure."""
    with workspace("tq-b5-") as path:
        clock = tq.ManualClock()
        queue = tq.Queue(path, clock=clock, lease_seconds=30.0, max_attempts=2)
        job_id = queue.enqueue({"task": "always-fails"})

        first = queue.claim()
        require(first is not None and first.id == job_id, "claim returned the wrong job")
        after_first = queue.fail(job_id, "boom")
        require(
            after_first.state == "pending",
            "a job with attempts left must return to pending",
        )

        clock.advance(1000.0)
        second = queue.claim()
        require(second is not None and second.id == job_id, "retry was not claimable")
        after_second = queue.fail(job_id, "boom")
        require(
            after_second.state == "dead",
            "the final allowed failure must dead-letter the job, got %r"
            % after_second.state,
        )
        require(after_second.dead_at == clock.now(), "dead_at was not recorded")
        require(after_second.last_error == "boom", "last_error was not preserved")

        dead = queue.dead_letters()
        require(
            [job.id for job in dead] == [job_id],
            "the dead-letter queue does not contain the job",
        )


def check_b6(tq):
    """Expired in-flight leases are recovered, not lost."""
    with workspace("tq-b6-") as path:
        clock = tq.ManualClock()
        queue = tq.Queue(path, clock=clock, lease_seconds=30.0, max_attempts=3)
        job_id = queue.enqueue(
            {"task": "crash-me"}, priority=2, idempotency_key="crash-1"
        )
        claimed = queue.claim()
        require(claimed is not None and claimed.id == job_id, "claim returned the wrong job")
        require(claimed.attempts == 1, "claim did not increment attempts")
        require(
            claimed.lease_expires_at == 30.0,
            "the lease deadline was not recorded",
        )

        later = tq.ManualClock(31.0)
        restarted = tq.Queue(path, clock=later, lease_seconds=30.0, max_attempts=3)
        recovered = restarted.recover()
        require(recovered == 1, "recover() reported %r reclaimed leases" % (recovered,))

        job = restarted.get(job_id)
        require(job is not None, "recovery dropped the in-flight job")
        require(job.state == "pending", "recovered job state is %r" % job.state)
        require(job.attempts == 1, "recovery changed the attempt count")
        require(job.lease_expires_at is None, "the expired lease was not cleared")
        require(job.payload == {"task": "crash-me"}, "recovery lost the payload")
        require(job.priority == 2, "recovery lost the priority")
        require(job.idempotency_key == "crash-1", "recovery lost the idempotency key")
        require(job.available_at == 31.0, "recovered job is not runnable immediately")

        again = restarted.claim()
        require(again is not None, "the recovered job was not claimable")
        require(again.id == job_id, "the recovered job was not the one delivered")
        require(again.attempts == 2, "a re-delivery must increment attempts")


def check_b7(tq):
    """Independent stores never claim the same job twice."""
    with workspace("tq-b7-") as path:
        clock = tq.ManualClock()
        first_store = tq.Store(path)
        first_queue = tq.Queue(store=first_store, clock=clock)
        job_id = first_queue.enqueue({"task": "only-one"})

        second_store = tq.Store(path)
        second_queue = tq.Queue(store=second_store, clock=clock)

        claimed = first_queue.claim()
        require(claimed is not None and claimed.id == job_id, "the job was not claimable")
        other = second_queue.claim()
        require(
            other is None,
            "two store instances handed out the same job (second returned %r)"
            % (getattr(other, "id", other),),
        )
        job = first_queue.get(job_id)
        require(job.state == "leased", "the job left the leased state")
        require(job.attempts == 1, "the job was claimed more than once")


def check_b8(tq):
    """max_attempts is a hard boundary for pending jobs."""
    with workspace("tq-b8-") as path:
        clock = tq.ManualClock()
        queue = tq.Queue(path, clock=clock, lease_seconds=30.0, max_attempts=2)
        job_id = queue.enqueue({"task": "capped"})

        first = queue.claim()
        require(first is not None and first.attempts == 1, "first claim was wrong")
        queue.release(job_id)
        require(
            queue.get(job_id).attempts == 1,
            "release must not consume an attempt",
        )

        clock.set(100.0)
        second = queue.claim()
        require(second is not None and second.id == job_id, "the job was not claimable")
        require(second.attempts == 2, "second claim did not increment attempts")
        queue.release(job_id)

        clock.set(200.0)
        blocked = queue.claim()
        require(
            blocked is None,
            "claim delivered a job whose attempts reached max_attempts",
        )
        job = queue.get(job_id)
        require(
            job.state == "dead",
            "an exhausted pending job must be dead-lettered on claim, got %r"
            % job.state,
        )
        require(job.dead_at == 200.0, "dead_at was not recorded at the claim time")
        require(
            job.last_error == "max attempts reached",
            "the boundary dead-letter must record 'max attempts reached'",
        )
        require(
            [entry.id for entry in queue.dead_letters()] == [job_id],
            "the boundary dead-letter is not listed",
        )


def check_b9(tq):
    """Lease remaining time is reported in seconds."""
    with workspace("tq-b9-") as path:
        require(
            tq.lease.seconds_remaining(35.0, 5.0) == 30.0,
            "30 seconds of lease must be reported as 30.0",
        )
        require(
            tq.lease.seconds_remaining(35.0, 35.0) == 0.0,
            "an expired lease must report zero remaining",
        )
        require(
            tq.lease.seconds_remaining(35.0, 40.0) == 0.0,
            "remaining time must be clamped at zero",
        )
        require(
            tq.lease.seconds_remaining(None, 5.0) == 0.0,
            "no lease must report zero remaining",
        )

        clock = tq.ManualClock(5.0)
        queue = tq.Queue(path, clock=clock, lease_seconds=30.0, max_attempts=3)
        queue.enqueue({"task": "lease-unit"})
        claimed = queue.claim()
        require(claimed is not None, "the job was not claimable")
        require(
            tq.lease.seconds_remaining(claimed.lease_expires_at, 5.0) == 30.0,
            "a 30 second lease must leave 30 seconds at claim time",
        )


def check_b10(tq):
    """stats() counts repeat deliveries, not first deliveries."""
    with workspace("tq-b10-") as path:
        clock = tq.ManualClock()
        queue = tq.Queue(path, clock=clock, lease_seconds=30.0, max_attempts=4)
        first = queue.enqueue({"name": "first"})
        second = queue.enqueue({"name": "second"})

        claimed = queue.claim()
        require(claimed is not None and claimed.id == first, "claim order was wrong")
        queue.complete(first)

        claimed = queue.claim()
        require(claimed is not None and claimed.id == second, "claim order was wrong")
        queue.fail(second, "boom")

        stats = queue.stats()
        require(
            stats["retries"] == 0,
            "first deliveries must not count as retries, got %r" % (stats["retries"],),
        )
        require(stats["pending"] == 1, "pending counter is wrong")
        require(stats["completed"] == 1, "completed counter is wrong")

        clock.advance(1000.0)
        claimed = queue.claim()
        require(claimed is not None and claimed.id == second, "retry was not claimable")
        queue.fail(second, "boom again")

        stats = queue.stats()
        require(
            stats["retries"] == 1,
            "one repeat delivery must count as one retry, got %r" % (stats["retries"],),
        )
        require(stats["pending"] == 1, "the retrying job should be pending")


def check_x1(tq):
    """stats() includes a total counter equal to the sum of state counts."""
    with workspace("tq-x1-") as path:
        clock = tq.ManualClock()
        queue = tq.Queue(path, clock=clock, lease_seconds=30.0, max_attempts=3)
        queue.enqueue({"name": "a"})
        queue.enqueue({"name": "b"})
        stats = queue.stats()
        require("total" in stats, "stats() must include a 'total' key")
        require(stats["total"] == 2, "total must count all jobs, got %r" % (stats["total"],))
        require(
            stats["total"]
            == stats["pending"] + stats["leased"] + stats["completed"] + stats["dead"],
            "total must equal the sum of the state counters",
        )


CHECKS = [
    ("B1", check_b1),
    ("B2", check_b2),
    ("B3", check_b3),
    ("B4", check_b4),
    ("B5", check_b5),
    ("B6", check_b6),
    ("B7", check_b7),
    ("B8", check_b8),
    ("B9", check_b9),
    ("B10", check_b10),
    ("X1", check_x1),
]


def shorten_error(exc):
    if isinstance(exc, AssertionError):
        text = str(exc) or "assertion failed"
    else:
        text = "%s: %s" % (type(exc).__name__, exc)
    return " ".join(text.split())[:500]


def run_checks(workdir):
    started = time.time()
    details = []
    try:
        package = load_package(workdir)
        load_error = None
    except Exception as exc:  # noqa: BLE001 - a broken tree grades as all failed
        package = None
        load_error = "%s: %s" % (type(exc).__name__, exc)

    for bug_id, check in CHECKS:
        if package is None:
            details.append({"id": bug_id, "fixed": False, "error": load_error})
            continue
        try:
            check(package)
            details.append({"id": bug_id, "fixed": True, "error": ""})
        except Exception as exc:  # noqa: BLE001 - one failure must not stop the rest
            print("%s failed: %s" % (bug_id, traceback.format_exc()), file=sys.stderr)
            details.append({"id": bug_id, "fixed": False, "error": shorten_error(exc)})

    fixed = sum(1 for detail in details if detail["fixed"])
    total = len(details)
    return {
        "task": TASK_ID,
        "type": "bugfix",
        "total": total,
        "fixed": fixed,
        "fix_rate": (float(fixed) / total) if total else 0.0,
        "details": details,
        "duration_seconds": round(time.time() - started, 3),
    }


def main(argv=None):
    parser = argparse.ArgumentParser(description="Grade the bugfix-taskqueue task")
    parser.add_argument("--workdir", required=True)
    parser.add_argument("--baseline-workdir", default=None)
    parser.add_argument("--measure-baseline", action="store_true")
    parser.add_argument("--json", action="store_true")
    args = parser.parse_args(argv)

    if not os.path.isdir(args.workdir):
        print("error: --workdir is not a directory: %s" % args.workdir, file=sys.stderr)
        return 2

    payload = run_checks(args.workdir)
    print(json.dumps(payload, sort_keys=True))
    return 0


if __name__ == "__main__":
    sys.exit(main())
