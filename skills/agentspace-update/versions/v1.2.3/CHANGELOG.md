# AGENTSPACE v1.2.3

Upgrade from v1.2.2. Date: 2026-09-08

## Summary

- **Three fixes in `scripts/parallel-workspace.sh` (driven by audit + expert consultation)**: (1) MERGELOCK stamp parsing gains a GNU date fallback — fixes the silent failure of stale-merge takeover on Linux (previously `date -u -j -f` was BSD-only; on GNU the error was swallowed, the stamp was always empty, and takeover never triggered, contradicting v1.2.0's automatic-takeover promise); (2) free-text fields ending with a backslash are hard-rejected on the write side (exit 3) — previously a desc ending with `\` fused with the row's `|` separator into a `\|` escape, and the next read-modify-write silently merged the desc/info columns; (3) an idempotent `--merge` rewrites the MERGELOCK stamp (semantic change: the 15-minute stale window now starts from "the last merge activity" instead of "the first entry" — an active holder renews on re-entry, and the threshold only detects death and no longer kills long merges by mistake).
- Design confirmation (no code change): `--init` remains a dumb table, without cross-checking the id's existence in plan/index.md — the runtime table does not depend on the bookkeeping surface's schema; ghost rows are visible via `--show` and can be cleared with `--remove`, and if ever needed, doctor can take this on as a report item.
- This version has no structural changes: no module/structure-tree/template/schema changes, no AGENTS.md text operations (no step 8b), no constants changes (`MERGE_STALE_SECONDS=900` keeps its value; only where the window starts counting changes).

## Changes

### [Fix] MERGELOCK stamp parsing: GNU date fallback (fixes silent stale takeover failure on Linux)

- **What**: the body of the `ws_merge_stamp_epoch` function in `AGENTSPACE/scripts/parallel-workspace.sh` is replaced with a BSD/GNU double fallback chain, verbatim:

  ```
  ws_merge_stamp_epoch() {  # <id> -> epoch or empty
    [ -f "$WS_FILE" ] || return 0
    ID="$1" awk -F'|' '$1 == "MERGELOCK" && $2 == ENVIRON["ID"] { print $3; exit }' "$WS_FILE" \
      | { IFS= read -r iso || true
          [ -n "${iso:-}" ] || return 0
          date -u -j -f "%Y-%m-%dT%H:%M:%SZ" "$iso" +%s 2>/dev/null \
            || date -u -d "$iso" +%s 2>/dev/null || true
        }
  }
  ```

  BSD `date -j -f` comes first (a success on the primary platform short-circuits), GNU `date -d` second; when both fail, the behavior matches the pre-fix behavior (empty stamp → no takeover → 60s wait + error + manual lever), and the failure direction is unchanged (fail-dead with a manual exit, never misjudging a live holder as stale). The "this script adds nothing platform-specific" wording in line 5 of the same file's header comment is rewritten in sync to describe the double fallback truthfully; the leftover sentence "UTC ISO-8601 compares correctly as plain strings" at the end of the stale comment block is deleted (the implementation never compared strings).
- **Why**: `date -u -j -f` is a BSD-only option; GNU coreutils date has no `-j`, and the error was swallowed by `2>/dev/null || true` → on Linux the stamp always parsed as empty → stale takeover never triggered, so every stuck merge slot degraded into a 60s wait plus manual recovery, contradicting v1.2.0's unconditional promise that "a MERGELOCK timestamp older than 15 minutes is judged stale and automatically reverted to doing and taken over". lib.sh itself uses stat double fallbacks everywhere, yet this script had introduced a platform branch with no fallback.
- **Migration**: **handled by step 8a — all `scripts/*.sh` are replaced wholesale by the canonical asset** (the only script actually changed in this version is `parallel-workspace.sh`). No manual workspace action; no step 8b.

### [Fix] hard-reject trailing backslashes in free text on the write side (exit 3)

- **What**: `AGENTSPACE/scripts/parallel-workspace.sh` gains a guard at argument-parsing time, `ws_cell_check`, rejecting values ending with `\` on all four free-text surfaces, verbatim:

  ```
  ws_cell_check() {  # <value> <field-label>
    case "$1" in
      *\\) ws_usage_err "$2 must not end with a backslash — it would fuse with the row's | separator into a literal \\| escape (drop the trailing backslash and retry)" ;;
    esac
  }
  ```

  Wired in four places (all in the pre-lock argument-parsing section, at the same layer as the existing usage errors): `--init`'s `<plan_desc>` and `[any_info]`; `--update`'s `--plan_desc` and `--any_info` (checked only when the corresponding `U_*_SET=1`); `--send`'s `--msg`. All go through `ws_usage_err` → exit 3, with zero writes to the data file. The exit-code contract line in the header comment gains "free-text field ending with a backslash".
- **Why**: row fields have no space padding (`PLAN|<id>|<state>|<desc>|<info>`); when desc ends with `\`, it forms a `\|` sequence with the following separator, and the shield in the read path `ws_field` swallows it as an escaped pipe — desc and info merge, the info content is lost, and the next `--update` / stale-takeover write-back cements the corruption (measured: `--init 9 'trailing\' 'keepme'` → after `--update 9 --state test`, desc=`trailing\|keepme` and info is lost). Rejecting rather than silently correcting matches the new-plan slug hard-rejection style; info/msg are the last field and immune today, and rejecting them too is insurance against future row formats gaining fields. Already corrupted historical rows need no migration: the data file is gitignored runtime state, and the worst case is `--remove` + `--init` to rebuild.
- **Migration**: **handled by step 8a — as above, `parallel-workspace.sh` is replaced wholesale by the canonical asset**. No manual workspace action; no step 8b.

### [Fix] idempotent --merge rewrites the MERGELOCK stamp (semantic change: the stale window counts from the last activity)

- **What**: in `AGENTSPACE/scripts/parallel-workspace.sh`, the idempotent branch of `op_merge` (when the plan row is already in merge) rewrites the stamp before returning, and the prompt text is updated, verbatim:

  ```
  if [ "$(ws_plan_state "$1")" = "merge" ]; then
    ws_set_merge_stamp "$1"   # renewal: the stale window runs from the LAST merge activity — an idempotent re-entry is proof of life
    printf 'already merge: plan %s (idempotent, merge window renewed — 短窗铁律: finish the real merge, then --remove %s)\n' "$1" "$1"
    ws_print_inbox "$1" "auto-return after --merge"
    return 0
  fi
  ```

  `ws_set_merge_stamp` goes through the existing single-lock + mktemp + atomic mv pipeline and introduces no new race.
- **Why**: the intent of the 900s threshold is dead-holder detection ("the merge slot stays stuck forever after the agent holding the merge state dies"). Under the old implementation, the 15-minute window was wall-clock time from the first entry, so an active holder (mediation of a conflict lasting more than 15 minutes) would have the slot grabbed by the next `--merge` and the state reverted — using a dead-holder detector to police live holders. An idempotent re-entry is an active action by the holder inside its lock, a natural proof-of-life: re-entry renews, a dead holder does not renew and is taken over as usual. **Semantic change**: the stale window changes from "counting from the first entry" to "counting from the last merge activity"; the threshold `MERGE_STALE_SECONDS=900` keeps its value.
- **Migration**: **handled by step 8a — as above, `parallel-workspace.sh` is replaced wholesale by the canonical asset**. No manual workspace action; no step 8b.

### [Fix] structure tree, templates, module list, table schema, AGENTS.md, constants: no changes

- **What**: apart from the three fixes in `parallel-workspace.sh` and three new kinds of assertions in `tests/t31-parallel-workspace.sh` (stale takeover with a GNU-emulated date / rejection of trailing backslashes on the four surfaces / idempotent stamp renewal overwriting the old stamp) this version has no changes. It adds no module, removes no module, changes no table column; the `结构` code block in `AGENTSPACE/AGENTS.md` gains no line and loses no line; the five `templates/*.md` and `.gitignore` are identical to v1.2.2; `versions/v1.2.3/architecture.json` differs from v1.2.2 only in the version field; there are no new constants (`MERGE_STALE_SECONDS` keeps its value and, by precedent, is not entered into architecture.json).
- **Why**: stated explicitly so the update agent does not invent structural work for this version, or invent 8b text operations for AGENTS.md.
- **Migration**: none — nothing to do. This version **has no step 8b**: do not change a single line of `AGENTSPACE/AGENTS.md`. If the workspace scan suggests a structure-tree/module/schema/AGENTS.md change is needed, it is outside v1.2.3; leave the workspace as is and report.
