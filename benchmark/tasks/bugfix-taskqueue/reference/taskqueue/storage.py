"""JSON-file persistence for the task queue.

The whole queue lives in a single JSON document inside a directory. Every
mutation goes through :meth:`Store.transaction`, which holds an exclusive
``flock`` for the complete read-modify-write cycle. The lock matters: two
processes (or two ``Store`` objects in one process) share the directory, and
a claim must be atomic across all of them.
"""

import contextlib
import fcntl
import json
import os
import tempfile

STORE_FILE = "queue.json"
LOCK_FILE = ".queue.lock"


class CorruptStore(Exception):
    """The queue document is missing, unreadable or has the wrong shape."""


def _empty_store():
    return {"next_seq": 0, "jobs": {}}


class Store:
    """Durable storage shared by any number of queue instances."""

    def __init__(self, directory):
        self.directory = os.path.abspath(directory)
        os.makedirs(self.directory, exist_ok=True)
        self.path = os.path.join(self.directory, STORE_FILE)
        self.lock_path = os.path.join(self.directory, LOCK_FILE)

    def _read_file(self):
        try:
            with open(self.path, "r", encoding="utf-8") as handle:
                data = json.load(handle)
        except FileNotFoundError:
            return _empty_store()
        except (OSError, ValueError) as exc:
            raise CorruptStore("cannot read %s: %s" % (self.path, exc))
        if not isinstance(data, dict) or not isinstance(data.get("jobs"), dict):
            raise CorruptStore("queue document has an unexpected shape")
        data.setdefault("next_seq", 1)
        return data

    def _write_file(self, data):
        fd, temporary = tempfile.mkstemp(
            dir=self.directory, prefix=".queue-", suffix=".tmp"
        )
        try:
            with os.fdopen(fd, "w", encoding="utf-8") as handle:
                json.dump(data, handle, sort_keys=True)
                handle.flush()
                os.fsync(handle.fileno())
            os.replace(temporary, self.path)
        except BaseException:
            try:
                os.unlink(temporary)
            except OSError:
                pass
            raise

    @contextlib.contextmanager
    def _locked(self):
        with open(self.lock_path, "a+", encoding="utf-8") as handle:
            fcntl.flock(handle.fileno(), fcntl.LOCK_EX)
            try:
                yield
            finally:
                fcntl.flock(handle.fileno(), fcntl.LOCK_UN)

    def read(self):
        """Return a fresh snapshot of the queue document."""
        with self._locked():
            return self._read_file()

    @contextlib.contextmanager
    def transaction(self):
        """Yield the queue document and persist it on a clean exit.

        The lock is held from before the read until after the write, so no
        other store can observe or modify a half-applied change.
        """
        with self._locked():
            data = self._read_file()
            yield data
            self._write_file(data)
