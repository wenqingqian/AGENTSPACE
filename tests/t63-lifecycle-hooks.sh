#!/usr/bin/env bash
# t63: plugin lifecycle hook contract — executes the exact command strings
# declared for Kimi (manifest hooks array), ZCode (hooks/hooks.json) and Codex
# (manifest hooks event map) as real subprocesses with hook stdin payloads,
# plus init --no-hooks workspace switches.
set -euo pipefail
. "$(dirname "$0")/lib.sh"

SB="$(mktemp -d /tmp/as-test-t63-XXXXXX)"
trap 'rm -rf "$SB"' EXIT

python3 - "$REPO" "$SB" <<'PY'
import json
import os
from pathlib import Path
import subprocess
import sys

repo = Path(sys.argv[1])
base = Path(sys.argv[2])


def build_fixture(name):
    proj = base / name
    ws = proj / "AGENTSPACE"
    reg = base / (name + "-registered")
    unreg = base / (name + "-unregistered")
    for d in (ws / "plan/todo/0001-draft-slug", ws / "plan/todo/0002-active-slug",
              ws / "plan/done/0003-done-slug", ws / "iterations", reg, unreg):
        d.mkdir(parents=True, exist_ok=True)
    (ws / ".agentspace-version.json").write_text('{"version":"2.0.1"}\n', encoding="utf-8")
    (ws / ".agentspace-repos").write_text(str(proj.resolve()) + "\n" + str(reg.resolve()) + "\n", encoding="utf-8")
    (ws / "plan.md").write_text("# Plans\n", encoding="utf-8")
    (ws / "plan/index.md").write_text("# Index\n", encoding="utf-8")
    (ws / "plan/todo/0001-draft-slug/plan.md").write_text("# draft plan\n", encoding="utf-8")
    (ws / "plan/todo/0001-draft-slug/progress.md").write_text("---\nstatus: todo\n---\n", encoding="utf-8")
    p2 = "plan:" + "0002"
    (ws / "plan/todo/0002-active-slug/plan.md").write_text(f"# {p2} active plan\n", encoding="utf-8")
    (ws / "plan/todo/0002-active-slug/progress.md").write_text(
        "---\nstatus: active\n---\n\n## Current state\n\n- Halfway through hook wiring.\n\n## Tasks\n\n- [ ] T01 [AC-1] Finish t63\n",
        encoding="utf-8")
    (ws / "plan/done/0003-done-slug/plan.md").write_text("# done plan\n", encoding="utf-8")
    (ws / "plan/done/0003-done-slug/progress.md").write_text("---\nstatus: done\n---\n", encoding="utf-8")
    (reg / "seed.txt").write_text("seed\n", encoding="utf-8")
    (unreg / "seed.txt").write_text("seed\n", encoding="utf-8")
    for d in (proj, reg, unreg, ws):
        subprocess.run(["git", "-C", str(d), "init", "-q", "-b", "main"], check=True)
        subprocess.run(["git", "-C", str(d), "-c", "user.name=t", "-c", "user.email=t@t", "add", "-A"], check=True)
        subprocess.run(["git", "-C", str(d), "-c", "user.name=t", "-c", "user.email=t@t", "commit", "-qm", "init"], check=True)
    return proj, ws, reg, unreg


kimi_manifest = json.loads((repo / "kimi.plugin.json").read_text(encoding="utf-8"))
zcode_hooks_doc = json.loads((repo / "hooks/hooks.json").read_text(encoding="utf-8"))
codex_manifest = json.loads((repo / ".codex-plugin/plugin.json").read_text(encoding="utf-8"))

assert "hooks" not in json.loads((repo / ".zcode-plugin/plugin.json").read_text(encoding="utf-8")), \
    "ZCode manifest must not duplicate root hooks/hooks.json (would double-run hooks)"

sources = {
    "kimi": {"PreToolUse": [h["command"] for h in kimi_manifest["hooks"] if h["event"] == "PreToolUse"],
             "SessionStart": [h["command"] for h in kimi_manifest["hooks"] if h["event"] == "SessionStart"],
             "Stop": [h["command"] for h in kimi_manifest["hooks"] if h["event"] == "Stop"]},
    "zcode": {"PreToolUse": [h["command"] for g in zcode_hooks_doc["hooks"]["PreToolUse"] for h in g["hooks"]],
              "SessionStart": [h["command"] for g in zcode_hooks_doc["hooks"]["SessionStart"] for h in g["hooks"]],
              "Stop": [h["command"] for g in zcode_hooks_doc["hooks"]["Stop"] for h in g["hooks"]]},
    "codex": {"PreToolUse": [h["command"] for g in codex_manifest["hooks"]["PreToolUse"] for h in g["hooks"]],
              "SessionStart": [h["command"] for g in codex_manifest["hooks"]["SessionStart"] for h in g["hooks"]],
              "Stop": [h["command"] for g in codex_manifest["hooks"]["Stop"] for h in g["hooks"]]},
}
for name, evs in sources.items():
    for ev in ("PreToolUse", "SessionStart", "Stop"):
        assert evs[ev], f"{name} declares no {ev} command"

assert next(h["matcher"] for h in kimi_manifest["hooks"] if h["event"] == "SessionStart") == "startup|resume|compact"
assert zcode_hooks_doc["hooks"]["SessionStart"][0]["matcher"] == "startup|resume|compact"
assert codex_manifest["hooks"]["SessionStart"][0]["matcher"] == "startup|resume|compact"


def run_declared(source, ev, payload, extra_env=None):
    env = dict(os.environ)
    for k in ("AGENTSPACE_NO_HOOKS", "CLAUDE_PROJECT_DIR", "ZCODE_PROJECT_DIR"):
        env.pop(k, None)
    env["AGENTSPACE_HOOK_STATE_DIR"] = str(base / "hook-state")
    if extra_env:
        env.update(extra_env)
    results = []
    for raw_cmd in sources[source][ev]:
        cmd = (raw_cmd.replace("${KIMI_PLUGIN_ROOT}", str(repo))
                      .replace("${ZCODE_PLUGIN_ROOT}", str(repo))
                      .replace("${CLAUDE_PLUGIN_ROOT}", str(repo))
                      .replace("${PLUGIN_ROOT}", str(repo)))
        proc = subprocess.run(["bash", "-c", cmd], input=json.dumps(payload),
                              capture_output=True, text=True, env=env, timeout=15)
        results.append((proc.returncode, proc.stdout, proc.stderr))
    return results


def expect_all(source, ev, payload, rc, out_check=None, extra_env=None):
    for got_rc, got_out, got_err in run_declared(source, ev, payload, extra_env):
        assert got_rc == rc, f"{source}/{ev} expected rc={rc}, got {got_rc}, stderr={got_err!r}, stdout={got_out!r}"
        if out_check:
            out_check(got_out, got_err)


proj, ws, reg, unreg = build_fixture("case")
ws_phys = ws.resolve()


def write_payload(tool, path):
    return {"hook_event_name": "PreToolUse", "session_id": "s1", "cwd": str(proj),
            "tool_name": tool, "tool_input": {"file_path": str(path)}}


def bash_payload(cmd, cwd=None):
    return {"hook_event_name": "PreToolUse", "session_id": "s1", "cwd": str(cwd or proj),
            "tool_name": "Bash", "tool_input": {"command": cmd}}


def check_deny(out, err):
    assert out == "", f"deny must keep stdout empty for strict schema runners, got {out!r}"
    assert err.strip(), "deny exit 2 must carry a non-empty stderr reason"


def check_clean_allow(out, err):
    assert out == "" and err == "", f"allow must be silent, got out={out!r} err={err!r}"


for source in sources:
    # AC-1: script-maintained views and pinned/done plan.md denied; draft and progress.md allowed.
    expect_all(source, "PreToolUse", write_payload("Write", ws / "plan.md"), 2, check_deny)
    expect_all(source, "PreToolUse", write_payload("Edit", ws / "plan/index.md"), 2, check_deny)
    expect_all(source, "PreToolUse", write_payload("Edit", ws / "iterations.md"), 2, check_deny)
    expect_all(source, "PreToolUse", write_payload("Write", ws / "plan/todo/0002-active-slug/plan.md"), 2, check_deny)
    expect_all(source, "PreToolUse", write_payload("Write", ws / "plan/done/0003-done-slug/plan.md"), 2, check_deny)
    expect_all(source, "PreToolUse", write_payload("Write", ws / "plan/todo/0001-draft-slug/plan.md"), 0, check_clean_allow)
    expect_all(source, "PreToolUse", write_payload("Edit", ws / "plan/todo/0002-active-slug/progress.md"), 0, check_clean_allow)
    expect_all(source, "PreToolUse", write_payload("Write", proj / "AGENTS.md"), 0, check_clean_allow)

    # AC-2: narrow git commit bypass rules.
    expect_all(source, "PreToolUse", bash_payload('git commit -m "feat: change"'), 2, check_deny)
    expect_all(source, "PreToolUse", bash_payload(f'git -C "{reg}" commit -m "feat: change"'), 2, check_deny)
    expect_all(source, "PreToolUse", bash_payload('git commit -m "feat: change"', cwd=reg), 2, check_deny, {"CLAUDE_PROJECT_DIR": str(proj)})
    expect_all(source, "PreToolUse", bash_payload(f'bash {ws}/scripts/commit-check.sh "{reg}" --commit "feat: x" && git commit -m "feat: x"'), 0, check_clean_allow)
    expect_all(source, "PreToolUse", bash_payload('git commit -m "feat: ledger"', cwd=ws_phys), 0, check_clean_allow)
    expect_all(source, "PreToolUse", bash_payload('git commit -m "feat: other"', cwd=unreg), 0, check_clean_allow)
    expect_all(source, "PreToolUse", bash_payload('git log --grep="commit"'), 0, check_clean_allow)
    expect_all(source, "PreToolUse", bash_payload('echo "git commit -m test"'), 0, check_clean_allow)
    expect_all(source, "PreToolUse", {"hook_event_name": "PreToolUse", "cwd": str(proj), "tool_name": "Read",
                                     "tool_input": {"file_path": str(ws / "plan.md")}}, 0, check_clean_allow)

    # AC-3: SessionStart run card shape and content.
    def check_card(out, err):
        assert err == "", f"SessionStart stderr should be empty, got {err!r}"
        doc = json.loads(out)
        assert set(doc.keys()) == {"hookSpecificOutput"}, f"unexpected top keys: {list(doc.keys())}"
        hso = doc["hookSpecificOutput"]
        assert set(hso.keys()) == {"hookEventName", "additionalContext"}, f"strict keys mismatch: {list(hso.keys())}"
        assert hso["hookEventName"] == "SessionStart"
        card = hso["additionalContext"]
        assert len(card) <= 1200, f"card too long: {len(card)}"
        assert "0002" in card and "branch=main" in card, f"card missing active plan or branch: {card}"

    expect_all(source, "SessionStart", {"hook_event_name": "SessionStart", "cwd": str(proj), "source": "startup"}, 0, check_card)
    expect_all(source, "SessionStart", {"hook_event_name": "SessionStart", "cwd": str(proj), "source": "resume"}, 0, check_card)
    expect_all(source, "SessionStart", {"hook_event_name": "SessionStart", "cwd": str(base / "no-such-ws"), "source": "startup"},
               0, check_clean_allow)
    expect_all(source, "SessionStart", {"hook_event_name": "SessionStart", "cwd": str(proj), "source": "compact"}, 0, check_card)

    # Stop: clean ledger passes silently; dirty ledger gets ONE exit-2 stderr reminder;
    # repeated unchanged state and stop_hook_active re-entry pass silently.
    assert subprocess.run(["git", "-C", str(ws), "status", "--porcelain"], capture_output=True, text=True).stdout.strip() == "", "t63 ws fixture not clean before Stop tests"
    dirty_file = ws / "agent-note.tmp.md"
    clean_stop = {"hook_event_name": "Stop", "cwd": str(proj), "session_id": f"stop-clean-{source}", "stop_hook_active": False}
    expect_all(source, "Stop", clean_stop, 0, check_clean_allow)
    dirty_file.write_text("agent progress note not yet committed\n", encoding="utf-8")
    dirty_stop = {"hook_event_name": "Stop", "cwd": str(proj), "session_id": f"stop-{source}", "stop_hook_active": False}
    expect_all(source, "Stop", dirty_stop, 2, check_deny)
    expect_all(source, "Stop", dirty_stop, 0, check_clean_allow)
    dirty_file.write_text("agent progress note updated again\n", encoding="utf-8")
    reentry_stop = dict(dirty_stop, stop_hook_active=True)
    expect_all(source, "Stop", reentry_stop, 0, check_clean_allow)

    # Disable switches: marker file and environment variable.
    off_file = ws / ".agentspace-hooks-off"
    off_file.write_text("disabled\n", encoding="utf-8")
    expect_all(source, "PreToolUse", write_payload("Write", ws / "plan.md"), 0, check_clean_allow)
    expect_all(source, "PreToolUse", bash_payload('git commit -m "x"'), 0, check_clean_allow)
    expect_all(source, "SessionStart", {"hook_event_name": "SessionStart", "cwd": str(proj), "source": "startup"}, 0, check_clean_allow)
    expect_all(source, "Stop", {"hook_event_name": "Stop", "cwd": str(proj), "session_id": f"off-stop-{source}", "stop_hook_active": False},
               0, check_clean_allow)
    off_file.unlink()
    expect_all(source, "PreToolUse", write_payload("Write", ws / "plan.md"), 0, check_clean_allow, {"AGENTSPACE_NO_HOOKS": "1"})
    expect_all(source, "SessionStart", {"hook_event_name": "SessionStart", "cwd": str(proj), "source": "startup"},
               0, check_clean_allow, {"AGENTSPACE_NO_HOOKS": "1"})
    expect_all(source, "Stop", {"hook_event_name": "Stop", "cwd": str(proj), "session_id": f"env-off-stop-{source}", "stop_hook_active": False},
               0, check_clean_allow, {"AGENTSPACE_NO_HOOKS": "1"})
    dirty_file.unlink()
    # Embedded ledger without its own .git must never report the parent host repo dirt.
    (base / "nogit-host" / "AGENTSPACE").mkdir(parents=True, exist_ok=True)
    ng_ws = base / "nogit-host" / "AGENTSPACE"
    (ng_ws / ".agentspace-version.json").write_text('{"version":"2.1.2"}\n', encoding="utf-8")
    expect_all(source, "Stop", {"hook_event_name": "Stop", "cwd": str(base / "nogit-host"), "session_id": f"nogit-{source}", "stop_hook_active": False},
               0, check_clean_allow)

# Init --no-hooks flag creates and commits .agentspace-hooks-off cleanly on fresh workspaces.
for sub, script in (("full", "skills/agentspace-init/scripts/init-agentspace.sh"),
                    ("light", "skills/agentspace-init-light/scripts/init-agentspace-light.sh")):
    target_proj = base / f"init-{sub}-nohooks"
    target_proj.mkdir()
    subprocess.run(["bash", str(repo / script), "--no-hooks"], cwd=str(target_proj), check=True, capture_output=True, text=True)
    target_ws = target_proj / "AGENTSPACE"
    assert (target_ws / ".agentspace-hooks-off").is_file(), f"{sub} init --no-hooks missing marker"
    status = subprocess.run(["git", "-C", str(target_ws), "status", "--porcelain"],
                            check=True, capture_output=True, text=True).stdout.strip()
    assert status == "", f"{sub} init --no-hooks left dirty ledger: {status!r}"

plain_proj = base / "init-plain"
plain_proj.mkdir()
subprocess.run(["bash", str(repo / "skills/agentspace-init-light/scripts/init-agentspace-light.sh")],
               cwd=str(plain_proj), check=True, capture_output=True, text=True)
assert not (plain_proj / "AGENTSPACE/.agentspace-hooks-off").exists(), "plain init must not create opt-out marker"

print("t63 python assertions passed")
PY

echo "PASS t63"
