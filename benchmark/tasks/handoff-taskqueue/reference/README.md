# taskqueue

A small durable, file-backed job queue for Python 3.8+ (standard library only).

```python
from taskqueue import ManualClock, Queue, Worker

clock = ManualClock()
queue = Queue(".queue-data", clock=clock, lease_seconds=30, max_attempts=3)
job_id = queue.enqueue({"kind": "resize", "width": 640}, priority=5)

worker = Worker(queue, handler=lambda job: {"ok": True})
worker.run_once()
clock.advance(30)

print(queue.stats())
```

The complete behavioral contract is in [SPEC.md](SPEC.md).

## Development

Run the visible test suite from this directory:

```
python3 -m unittest discover -s tests -v
```
