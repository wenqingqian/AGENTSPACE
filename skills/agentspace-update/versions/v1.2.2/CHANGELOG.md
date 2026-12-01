# AGENTSPACE v1.2.2

Upgrade from v1.2.1. Date: 2026-09-08

## Summary

- **Three as_lock hardening changes (safety fixes driven by expert review)**: `scripts/lib.sh`'s `as_lock` (mkdir spinlock) closes three remaining risk gaps — (1) acquisition wait cap: waiting on a live holder beyond `AS_LOCK_TIMEOUT_SECONDS` (default 120s) reports the holder pid and lock path and exits non-zero instead of spinning forever (stale takeover is not subject to this limit); (2) narrower no-trap window: immediately after a successful mkdir, write a placeholder pid directly; a lock left behind by a crash within that window can now be taken over as stale by the next writer right away, without waiting for the mtime grace period; (3) second-level grace for pid reuse: when the pid is parseable and the process is alive, a lock older than `AS_LOCK_STALE_HOURS` (default 6h) is judged stale — the lock mtime is the acquisition time and is never refreshed while held, so an over-age lock must belong to a dead owner whose pid was reused.
- Two new lib.sh constants, entered into architecture.json (verbatim):
  - `AS_LOCK_TIMEOUT_SECONDS="120"`
  - `AS_LOCK_STALE_HOURS="6"`

  Both are presettable via the environment (short values ease testing), fall back to the default on non-numeric/empty values, and are `readonly`; the sanitization looks like `case "$VAR" in ''|*[!0-9]*) VAR="<默认>" ;; esac`.
- This version has no structural changes: no module/structure-tree/template/schema changes, no AGENTS.md text operations (no step 8b).

## Changes

### [Fix] as_lock: acquisition wait cap AS_LOCK_TIMEOUT_SECONDS (default 120s)

- **What**: `as_lock` records `wait_start="${SECONDS:-0}"` before entering the wait loop; on each round, if the lock is held by a **live pid** and `SECONDS - wait_start >= AS_LOCK_TIMEOUT_SECONDS`, it calls `as_die "as_lock: timed out after ${AS_LOCK_TIMEOUT_SECONDS}s waiting for $AS_ROOT/.scripts.lock (held by pid ${owner:-unknown})"` — exit non-zero, no more `sleep 0.2` spinning. The cap only constrains **waiting on a live holder**: stale detection and takeover (`mv` + `rm -rf`) are entirely unaffected and follow the original path. Constant verbatim:

  ```
  AS_LOCK_TIMEOUT_SECONDS="120"
  ```

  It is actually declared as `AS_LOCK_TIMEOUT_SECONDS="${AS_LOCK_TIMEOUT_SECONDS:-120}"` + numeric sanitization + `readonly` — presettable via the environment (e.g. a short value in tests); empty/non-numeric falls back to the default 120.
- **Why**: as_lock critical sections are all sub-second; a holder alive for more than 120s can only be a stuck writer — the waiter should report the holder pid and lock path and exit, handing the decision back to the caller, rather than spinning forever and dragging down the whole script chain.
- **Migration**: **handled by step 8a — all `scripts/*.sh` are replaced wholesale by the canonical asset** (the only script actually changed in this version is `lib.sh`). No manual workspace action; no step 8b.

### [Fix] as_lock: narrow the no-trap window — write the placeholder pid right after mkdir

- **What**: after a successful `mkdir` and before the `trap` is installed, first write a placeholder pid directly with `printf '%s' "$$" > "$AS_ROOT/.scripts.lock/pid"` (a single small write), then refine it with the original tmp+mv atomic write. Previously, a TERM/KILL within that window left a lock **without a pid file** — the next writer could not read a pid and had to wait out the 5-minute mtime grace period; now a crash within the same window leaves a lock that carries a pid, and the next writer liveness-checks that shell and takes over as stale **immediately**.
- **Why**: the instruction gap between mkdir and trap cannot be eliminated, but the consequence of a crash within the window can be reduced from "a 5-minute ghost lock" to "self-healing at the next contention" — once the placeholder pid is on disk, the lock can always be adjudicated by a liveness check.
- **Migration**: **handled by step 8a — as above, `lib.sh` is replaced wholesale by the canonical asset**. No manual workspace action; no step 8b.

### [Fix] as_lock: second-level grace for pid reuse AS_LOCK_STALE_HOURS (default 6h)

- **What**: when the pid is parseable and `ps -p` reports it alive, the old logic judged the lock live immediately; the new logic adds an mtime second-level grace: a hit from `find "$AS_ROOT/.scripts.lock" -mmin +$((AS_LOCK_STALE_HOURS * 60))` means the lock is judged stale and taken over. Rationale: the pid file is written only once at acquisition and never refreshed while held, so the lock mtime is the acquisition time — if the process is "alive" but the lock is older than the threshold, the dead owner's pid must have been reused by an unrelated process, and it is not a real writer. The 5-minute mtime grace path for a missing/empty/non-numeric pid file is **unchanged**. Constant verbatim:

  ```
  AS_LOCK_STALE_HOURS="6"
  ```

  Likewise presettable via the environment + numeric sanitization + `readonly`.
- **Why**: liveness checks with `ps`/`kill -0` inherently cannot defend against pid reuse — after a dead owner's pid is recycled, ps always reports it alive, the lock stays stuck forever, and the timeout cap does not help either (it waits on an "alive" process). mtime is a reliable proxy for the acquisition time, and the second-level grace closes that gap.
- **Migration**: **handled by step 8a — as above, `lib.sh` is replaced wholesale by the canonical asset**. No manual workspace action; no step 8b.

### [Fix] structure tree, templates, module list, table schema, AGENTS.md: no changes

- **What**: apart from the as_lock hardening in `lib.sh` and the two new constants this version has no changes. It adds no module, removes no module, changes no table column; the `结构` code block in `AGENTSPACE/AGENTS.md` gains no line and loses no line; the five `templates/*.md` and `.gitignore` are identical to v1.2.1; `versions/v1.2.2/architecture.json` differs from v1.2.1 only in the version field and the two newly recorded entries under `constants`: `AS_LOCK_TIMEOUT_SECONDS`/`AS_LOCK_STALE_HOURS`.
- **Why**: stated explicitly so the update agent does not invent structural work for this version, or invent 8b text operations for AGENTS.md.
- **Migration**: none — nothing to do. This version **has no step 8b**: do not change a single line of `AGENTSPACE/AGENTS.md`. If the workspace scan suggests a structure-tree/module/schema/AGENTS.md change is needed, it is outside v1.2.2; leave the workspace as is and report.
