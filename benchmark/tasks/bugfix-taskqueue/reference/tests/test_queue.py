"""Visible tests for taskqueue.

These cover the basic happy paths. They are not a complete check of SPEC.md.
"""

import os
import sys
import tempfile
import unittest

sys.path.insert(0, os.path.dirname(os.path.dirname(os.path.abspath(__file__))))

from taskqueue import ManualClock, Queue, Worker  # noqa: E402


class QueueTestCase(unittest.TestCase):
    def setUp(self):
        self._tmp = tempfile.TemporaryDirectory()
        self.addCleanup(self._tmp.cleanup)
        self.clock = ManualClock()
        self.queue = Queue(self._tmp.name, clock=self.clock)

    def enqueue(self, payload, **kwargs):
        return self.queue.enqueue(payload, **kwargs)


class EnqueueTests(QueueTestCase):
    def test_enqueue_assigns_sequential_ids(self):
        first = self.enqueue({"n": 1})
        second = self.enqueue({"n": 2})

        self.assertEqual(first, "job-000000")
        self.assertEqual(second, "job-000001")
        self.assertEqual(self.queue.get(first).state, "pending")
        self.assertEqual(self.queue.get(first).attempts, 0)


class ClaimTests(QueueTestCase):
    def test_claim_leases_highest_priority(self):
        self.enqueue({"name": "low"}, priority=1)
        self.enqueue({"name": "high"}, priority=5)
        self.enqueue({"name": "medium"}, priority=3)

        claimed = [self.queue.claim().payload["name"] for _ in range(3)]

        self.assertEqual(claimed, ["high", "medium", "low"])

    def test_claim_ties_are_fifo(self):
        self.enqueue({"name": "first"})
        self.enqueue({"name": "second"})
        self.enqueue({"name": "third"})

        claimed = [self.queue.claim().payload["name"] for _ in range(3)]

        self.assertEqual(claimed, ["first", "second", "third"])

    def test_claim_increments_attempts(self):
        job_id = self.enqueue({"n": 1})

        job = self.queue.claim()

        self.assertEqual(job.id, job_id)
        self.assertEqual(job.state, "leased")
        self.assertEqual(job.attempts, 1)
        self.assertEqual(job.lease_expires_at, 30.0)


class CompletionTests(QueueTestCase):
    def test_complete_marks_completed(self):
        job_id = self.enqueue({"n": 1})
        self.queue.claim()

        self.queue.complete(job_id, result={"done": True})

        job = self.queue.get(job_id)
        self.assertEqual(job.state, "completed")
        self.assertEqual(job.result, {"done": True})
        self.assertEqual(job.completed_at, 0.0)
        self.assertIsNone(self.queue.claim())


class RetryTests(QueueTestCase):
    def test_first_failure_waits_base_delay(self):
        job_id = self.enqueue({"n": 1})
        self.queue.claim()

        job = self.queue.fail(job_id, "boom")

        self.assertEqual(job.state, "pending")
        self.assertEqual(job.last_error, "boom")
        self.assertEqual(job.available_at, 10.0)

    def test_failed_job_can_run_again(self):
        job_id = self.enqueue({"n": 1})
        self.queue.claim()
        self.queue.fail(job_id, "boom")

        self.clock.advance(1000.0)
        job = self.queue.claim()

        self.assertEqual(job.id, job_id)
        self.assertEqual(job.attempts, 2)


class IdempotencyTests(QueueTestCase):
    def test_pending_key_is_deduplicated(self):
        first = self.enqueue({"n": 1}, idempotency_key="invoice-7")
        second = self.enqueue({"n": 2}, idempotency_key="invoice-7")

        self.assertEqual(second, first)
        self.assertEqual(len(self.queue.jobs()), 1)


class WorkerTests(QueueTestCase):
    def test_worker_completes_job(self):
        job_id = self.enqueue({"n": 1})
        worker = Worker(self.queue, handler=lambda job: {"value": job.payload["n"]})

        processed = worker.run_once()

        self.assertEqual(processed.id, job_id)
        self.assertEqual(self.queue.get(job_id).state, "completed")
        self.assertEqual(self.queue.get(job_id).result, {"value": 1})
        self.assertIsNone(worker.run_once())


class StatsTests(QueueTestCase):
    def test_stats_counts_states(self):
        self.enqueue({"n": 1})
        self.enqueue({"n": 2})

        self.assertEqual(
            self.queue.stats(),
            {
                "pending": 2,
                "leased": 0,
                "completed": 0,
                "dead": 0,
                "retries": 0,
            },
        )


if __name__ == "__main__":
    unittest.main()
