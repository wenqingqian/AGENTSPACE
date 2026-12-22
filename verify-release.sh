#!/usr/bin/env bash
# Dev tool — repo root only, NOT part of the deployed plugin.
# Release gate. Read-only. Checks (exit 0 = release-ready):
#   [0] JSON validity            [5] asset <-> architecture file inventory
#   [1] version consistency      [6] section/column contract in assets
#                                (+[6b] reverse AGENTS.md sections)
#   [1b] archive marker          [7] bash -n on all .sh
#   [1c] Codex manifest          [8] bilingual sync (skills)
#   [1d] Kimi manifest           [9] SKILL size budget
#   [2] archive chain            [10] README release history
#                                [11] release rehearsal
#   [3] CHANGELOG quality        [12] realized-literal guard (self-hosting)
#   [4] constants contract (+reverse: lib.sh COMMIT_* → architecture)
#   [13] assets gitignore contracts
#   [14] skill/command frontmatter YAML (real PyYAML parse)
#   [15] init-light asset contract (subset of latest archive)
#   [16] AGENTS.md asset snapshots (every archive from v1.7.1; newest = assets)
#   [17] context budget (AGENTS.md sizes, daily skill lines, descriptions)
#   [18] shipped entry-file links (nothing broken beyond the allowlist)
#   [19] benchmark note (report-only: new release line due / not due)
# Usage: bash verify-release.sh
set -euo pipefail
# Byte-exact, locale-independent semantics for the whole gate (grep/sed/python
# included) — mirrors lib.sh's own LC_ALL=C export.
export LC_ALL=C

ROOT="$(cd "$(dirname "$0")" && pwd)"
VERSIONS="$ROOT/skills/agentspace-update/versions"
ASSETS="$ROOT/skills/agentspace-init/assets/agentspace"
issues=0

echo "== AGENTSPACE verify-release: $ROOT =="

# --- [0] JSON validity ------------------------------------------------------
echo "[0] JSON validity"
JSON_FILES=( "$ROOT/.zcode-plugin/plugin.json" "$ROOT/.codex-plugin/plugin.json" "$ROOT/kimi.plugin.json" "$ROOT/marketplace.json" "$ROOT/hooks/hooks.json" "$ASSETS/.agentspace-version.json" "$ASSETS/.agentspace-architecture.json" "$ASSETS/templates/plan-schema.json" "$VERSIONS"/v*/architecture.json )
for f in "${JSON_FILES[@]}"; do
  if ! python3 -m json.tool "$f" >/dev/null 2>&1; then
    echo "  [issue] invalid JSON: ${f#$ROOT/}"
    issues=$((issues+1))
  fi
done

# --- [1-6] metadata & contract checks (single python pass) ------------------
echo "[1] version consistency"
echo "[1b] archive vs deployed marker"
echo "[1c] Codex manifest contract"
echo "[1d] Kimi manifest contract"
echo "[1e] plugin hook file/map contracts"
echo "[2] archive chain"
echo "[3] CHANGELOG quality"
echo "[4] constants contract"
echo "[5] asset <-> architecture inventory"
echo "[6] section/column contract in assets"
if ! META_OUT="$(python3 - "$ROOT" "$VERSIONS" "$ASSETS" <<'EOF'
import json, os, re, sys
root, versions, assets = sys.argv[1], sys.argv[2], sys.argv[3]
issues = []

def jget(path, fn):
    try:
        return fn(json.load(open(path)))
    except Exception:
        return None

def vkey(s):
    return tuple(int(x) for x in s.split("."))

dirs = [d for d in os.listdir(versions) if re.match(r"^v\d+\.\d+\.\d+$", d)]
dirs.sort(key=lambda d: vkey(d[1:]))

# [1] version consistency across markers
latest = dirs[-1][1:] if dirs else None
marks = {
    ".zcode-plugin/plugin.json": jget(f"{root}/.zcode-plugin/plugin.json", lambda d: d["version"]),
    ".codex-plugin/plugin.json": jget(f"{root}/.codex-plugin/plugin.json", lambda d: d["version"]),
    "kimi.plugin.json": jget(f"{root}/kimi.plugin.json", lambda d: d["version"]),
    "marketplace.json": jget(f"{root}/marketplace.json", lambda d: d["version"]),
    "marketplace.json plugins[0]": jget(f"{root}/marketplace.json", lambda d: d["plugins"][0]["version"]),
    "assets/.agentspace-version.json": jget(f"{assets}/.agentspace-version.json", lambda d: d["version"]),
    "assets/.agentspace-architecture.json": jget(f"{assets}/.agentspace-architecture.json", lambda d: d["version"]),
    "init-light assets/.agentspace-architecture.json": jget(f"{root}/skills/agentspace-init-light/assets/agentspace/.agentspace-architecture.json", lambda d: d["version"]),
}
for k, v in marks.items():
    if v != latest:
        issues.append(f"[1] version mismatch: {k}={v}, latest archive v{latest}")

# [1c] Codex manifest contract: portable release-gate subset of the Codex
# ingestion schema. The release procedure additionally runs the official Codex
# validator; this local check prevents obvious drift on machines without it.
codex = jget(f"{root}/.codex-plugin/plugin.json", lambda x: x)
allowed_top = {
    "id", "name", "version", "description", "skills", "apps", "mcpServers",
    "interface", "author", "homepage", "repository", "license", "keywords", "hooks",
}
if not isinstance(codex, dict):
    issues.append("[1c] .codex-plugin/plugin.json missing or invalid")
else:
    unknown = sorted(set(codex) - allowed_top)
    if unknown:
        issues.append(f"[1c] unsupported top-level fields: {', '.join(unknown)}")
    for field in ("name", "version", "description"):
        if not isinstance(codex.get(field), str) or not codex[field].strip():
            issues.append(f"[1c] required non-empty field: {field}")
    if codex.get("name") != "agentspace":
        issues.append(f"[1c] plugin name must be agentspace, got {codex.get('name')!r}")
    skills_path = str(codex.get("skills", "")).rstrip("/")
    if skills_path not in ("skills", "./skills"):
        issues.append(f"[1c] skills path must resolve to skills, got {codex.get('skills')!r}")
    author = codex.get("author")
    if not isinstance(author, dict) or not isinstance(author.get("name"), str) or not author["name"].strip():
        issues.append("[1c] author.name is required")
    interface = codex.get("interface")
    required_interface = (
        "displayName", "shortDescription", "longDescription", "developerName", "category",
    )
    if not isinstance(interface, dict):
        issues.append("[1c] interface object is required")
    else:
        for field in required_interface:
            if not isinstance(interface.get(field), str) or not interface[field].strip():
                issues.append(f"[1c] required non-empty interface.{field}")
        caps = interface.get("capabilities")
        if not isinstance(caps, list) or not all(isinstance(x, str) and x.strip() for x in caps):
            issues.append("[1c] interface.capabilities must be an array of non-empty strings")
        prompts = interface.get("defaultPrompt")
        if (not isinstance(prompts, list) or not prompts or len(prompts) > 3
                or not all(isinstance(x, str) and x.strip() and len(x) <= 128 for x in prompts)):
            issues.append("[1c] interface.defaultPrompt must contain 1-3 non-empty strings <=128 chars")
        for field in ("composerIcon", "logo", "logoDark"):
            raw = interface.get(field)
            if raw is None:
                continue
            if not isinstance(raw, str) or not raw.startswith("./") or ".." in raw.split("/"):
                issues.append(f"[1c] interface.{field} must be a safe relative path")
            elif not os.path.isfile(os.path.join(root, raw[2:])):
                issues.append(f"[1c] interface.{field} asset missing: {raw}")

# [1d] Kimi manifest contract: portable release-gate subset of the Kimi
# ingestion schema (kimi.plugin.json — name required, [a-z0-9][a-z0-9_-]{0,63}).
# Kimi installs via /plugins install (local/zip/GitHub); no marketplace file.
kimi = jget(f"{root}/kimi.plugin.json", lambda x: x)
kimi_allowed_top = {
    "name", "version", "description", "keywords", "author", "homepage",
    "license", "interface", "skills", "agents", "commands", "mcpServers",
    "hooks", "sessionStart", "systemPrompt", "systemPromptPath",
}
if not isinstance(kimi, dict):
    issues.append("[1d] kimi.plugin.json missing or invalid")
else:
    unknown = sorted(set(kimi) - kimi_allowed_top)
    if unknown:
        issues.append(f"[1d] unsupported top-level fields: {', '.join(unknown)}")
    for field in ("name", "version", "description"):
        if not isinstance(kimi.get(field), str) or not kimi[field].strip():
            issues.append(f"[1d] required non-empty field: {field}")
    kimi_name = kimi.get("name", "")
    if kimi_name != "agentspace":
        issues.append(f"[1d] plugin name must be agentspace, got {kimi_name!r}")
    elif not re.fullmatch(r"[a-z0-9][a-z0-9_-]{0,63}", kimi_name):
        issues.append(f"[1d] plugin name violates [a-z0-9][a-z0-9_-]{{0,63}}: {kimi_name!r}")
    skills_path = str(kimi.get("skills", "")).rstrip("/")
    if skills_path not in ("skills", "./skills"):
        issues.append(f"[1d] skills path must resolve to skills, got {kimi.get('skills')!r}")
    kimi_cmds = kimi.get("commands")
    if not isinstance(kimi_cmds, str) or not kimi_cmds.startswith("./") or ".." in kimi_cmds.split("/") or kimi_cmds.rstrip("/") != "./commands":
        issues.append(f"[1d] commands must be ./commands/, got {kimi_cmds!r}")
    elif not os.path.isdir(os.path.join(root, "commands")):
        issues.append("[1d] commands directory missing")
    kimi_events = {
        "UserPromptSubmit", "UserPromptQueued", "PreToolUse", "Stop", "TurnStarted",
        "PostToolUse", "PostToolUseFailure", "PermissionRequest", "PermissionResult",
        "SessionStart", "SessionEnd", "SessionHeartbeat", "SubagentStart", "SubagentStop",
        "TaskStarted", "StopFailure", "Interrupt", "PreCompact", "PostCompact", "Notification",
    }
    if "hooks" in kimi:
        kh = kimi["hooks"]
        if not isinstance(kh, list):
            issues.append("[1d] hooks must be an array")
        else:
            for idx, h in enumerate(kh):
                if not isinstance(h, dict) or set(h) - {"event", "matcher", "command", "timeout"}:
                    issues.append(f"[1d] hooks[{idx}] has unknown or non-object fields")
                    continue
                if h.get("event") not in kimi_events:
                    issues.append(f"[1d] hooks[{idx}] unsupported event: {h.get('event')!r}")
                if not isinstance(h.get("command"), str) or not h["command"].strip():
                    issues.append(f"[1d] hooks[{idx}] command must be a non-empty string")
                if "matcher" in h and not isinstance(h["matcher"], str):
                    issues.append(f"[1d] hooks[{idx}] matcher must be a string")
                if "timeout" in h and (isinstance(h["timeout"], bool) or not isinstance(h["timeout"], int) or not 1 <= h["timeout"] <= 600):
                    issues.append(f"[1d] hooks[{idx}] timeout must be an integer in 1..600")

# [1e] Plugin hook file / manifest object contracts (ZCode hooks/hooks.json and Codex hooks map).
zcode_hook_events = {
    "SessionStart", "UserPromptSubmit", "PreToolUse", "PermissionRequest",
    "PostToolUse", "PostToolUseFailure", "Stop",
}
codex_hook_events = zcode_hook_events | {
    "PreCompact", "PostCompact", "SessionEnd", "SubagentStart", "SubagentStop", "Interrupt",
}
zcode_cmd_keys = {"type", "command", "shell", "timeout", "timeoutMs", "statusMessage"}


def check_event_map(ev_map, allowed_events, label, allow_timeout_ms):
    if not isinstance(ev_map, dict):
        issues.append(f"{label}: event map must be an object")
        return
    for ev, groups in ev_map.items():
        if ev not in allowed_events:
            issues.append(f"{label}: unsupported event {ev!r}")
            continue
        if not isinstance(groups, list) or not groups:
            issues.append(f"{label}.{ev}: must be a non-empty list")
            continue
        for gi, grp in enumerate(groups):
            if not isinstance(grp, dict) or set(grp) - {"matcher", "hooks"}:
                issues.append(f"{label}.{ev}[{gi}]: group allows only matcher/hooks")
                continue
            if "matcher" in grp:
                if not isinstance(grp["matcher"], str):
                    issues.append(f"{label}.{ev}[{gi}]: matcher must be a string")
                else:
                    try:
                        re.compile(grp["matcher"])
                    except re.error:
                        issues.append(f"{label}.{ev}[{gi}]: invalid matcher regex")
            inner = grp.get("hooks")
            if not isinstance(inner, list) or not inner:
                issues.append(f"{label}.{ev}[{gi}].hooks: non-empty list required")
                continue
            for hi, h in enumerate(inner):
                tag = f"{label}.{ev}[{gi}].hooks[{hi}]"
                if not isinstance(h, dict) or h.get("type") != "command":
                    issues.append(f"{tag}: only type=command hooks are allowed here")
                    continue
                allowed_keys = set(zcode_cmd_keys) if allow_timeout_ms else {"type", "command", "timeout"}
                if set(h) - allowed_keys:
                    issues.append(f"{tag}: unexpected keys {sorted(set(h) - allowed_keys)}")
                if not isinstance(h.get("command"), str) or not h["command"].strip():
                    issues.append(f"{tag}: command must be a non-empty string")
                if "timeout" in h and (isinstance(h["timeout"], bool) or not isinstance(h["timeout"], (int, float)) or not 1 <= h["timeout"] <= 600):
                    issues.append(f"{tag}: timeout must be 1..600 seconds")
                if allow_timeout_ms and "timeoutMs" in h and (isinstance(h["timeoutMs"], bool) or not isinstance(h["timeoutMs"], (int, float)) or h["timeoutMs"] < 1):
                    issues.append(f"{tag}: timeoutMs must be positive")


codex_hooks = codex.get("hooks") if isinstance(codex, dict) else None
if codex_hooks is not None:
    check_event_map(codex_hooks, codex_hook_events, "[1c] codex.hooks", False)
zh_doc = jget(f"{root}/hooks/hooks.json", lambda x: x)
if not isinstance(zh_doc, dict) or set(zh_doc) - {"hooks", "description"} or not isinstance(zh_doc.get("hooks"), dict):
    issues.append("[1e] hooks/hooks.json must be an object with a hooks map")
else:
    check_event_map(zh_doc["hooks"], zcode_hook_events, "[1e] hooks/hooks.json", True)
    kimi_interface = kimi.get("interface")
    required_interface_kimi = (
        "displayName", "shortDescription", "longDescription", "developerName", "websiteURL",
    )
    if not isinstance(kimi_interface, dict):
        issues.append("[1d] interface object is required")
    else:
        for field in required_interface_kimi:
            if not isinstance(kimi_interface.get(field), str) or not kimi_interface[field].strip():
                issues.append(f"[1d] required non-empty interface.{field}")

# [1b] deployed marker must not drift from the latest archive (modulo version)
if latest:
    arch_doc = jget(f"{versions}/v{latest}/architecture.json", lambda x: x)
    marker_doc = jget(f"{assets}/.agentspace-architecture.json", lambda x: x)
    if arch_doc is None or marker_doc is None:
        issues.append("[1b] archive or deployed marker unreadable")
    else:
        a = dict(arch_doc); m = dict(marker_doc)
        a.pop("version", None); m.pop("version", None)
        if a != m:
            issues.append(f"[1b] deployed .agentspace-architecture.json differs from v{latest} archive (files/constants/modules drift)")

# [2] archive chain: starts at v0.1.0, contiguous, architecture version matches
if not dirs:
    issues.append("[2] no version archives found")
else:
    if dirs[0] != "v0.1.0":
        issues.append(f"[2] chain must start at v0.1.0, found {dirs[0]}")
    for i, d in enumerate(dirs):
        arch = jget(f"{versions}/{d}/architecture.json", lambda x: x)
        if arch is None:
            issues.append(f"[2] {d}: architecture.json invalid/missing")
        elif arch.get("version") != d[1:]:
            issues.append(f"[2] {d}: architecture.json version={arch.get('version')} != dir name")
        clpath = f"{versions}/{d}/CHANGELOG.md"
        if not os.path.exists(clpath):
            issues.append(f"[2] {d}: CHANGELOG.md missing")
        elif i > 0 and f"Upgrade from v{dirs[i-1][1:]}" not in open(clpath).read():
            issues.append(f"[2] {d}: CHANGELOG does not declare 'Upgrade from v{dirs[i-1][1:]}'")

# [3] CHANGELOG quality (v0.1.0 is the baseline release note — no migration duty)
for d in dirs:
    if d == "v0.1.0":
        continue
    clpath = f"{versions}/{d}/CHANGELOG.md"
    if not os.path.exists(clpath):
        continue
    cl = open(clpath).read()
    if "## Summary" not in cl or "## Changes" not in cl:
        issues.append(f"[3] {d}: CHANGELOG missing ## Summary / ## Changes")
    if "### [" not in cl:
        issues.append(f"[3] {d}: CHANGELOG has no '### [Tag]' change blocks")
    if "**Migration" not in cl:
        issues.append(f"[3] {d}: CHANGELOG has no '**Migration' guidance")
    # Changelog language (DEVELOPMENT.md): English for every archive. The
    # historical Chinese changelogs were translated in the v1.7.4 follow-up;
    # quoted legacy anchors, code blocks and commands stay verbatim (they are
    # data the migration executes), but the prose and headings are English.
    sec = re.search(r"## Summary\n(.*?)(?:\n## |\Z)", cl, re.S)
    # quoted legacy literals in inline code are migration data, not prose
    bt = chr(96)
    summary = re.sub(bt + "[^" + bt + "]*" + bt, "", sec.group(1)) if sec else ""
    if not sec or re.search(r"[\u4e00-\u9fff]", summary):
        issues.append(f"[3] {d}: Summary section carries CJK characters outside inline code (CHANGELOG.md must be English per DEVELOPMENT.md)")

# [4] constants contract: SEC_/STATUS_ in lib.sh, RESULT_/RESUME_ in templates.
# Reverse pass: every constant declared readonly in lib.sh must exist in the
# architecture snapshot — the forward pass only catches arch→lib drift; a new
# lib.sh constant shipped without its architecture record would pass silently.
arch = jget(f"{versions}/v{latest}/architecture.json", lambda x: x) if latest else None
if arch:
    lib_sh = open(f"{assets}/scripts/lib.sh").read()
    tmpls = "".join(open(f"{assets}/templates/{f}").read()
                    for f in os.listdir(f"{assets}/templates") if f.endswith(".md"))
    for name, val in arch.get("constants", {}).items():
        if f'{name}="{val}"' not in lib_sh:
            issues.append(f"[4] constant {name}={val!r} (name=value pair) missing in assets/scripts/lib.sh")
        if name.startswith(("RESULT_", "RESUME_")) and val not in tmpls:
            issues.append(f"[4] constant {name}={val!r} missing in assets/templates/*.md")
    for m in re.finditer(r'readonly ([A-Z][A-Z0-9_]+)=', lib_sh):
        if m.group(1) not in arch.get("constants", {}):
            issues.append(f"[4] lib.sh constant {m.group(1)} missing from architecture constants (reverse pass)")

# [5] file inventory: every architecture file exists in assets, and vice versa
if arch:
    for path, meta in arch.get("files", {}).items():
        if not os.path.exists(f"{assets}/{path}"):
            issues.append(f"[5] architecture file missing in assets: {path}")
    for root_dir, _dirs, files in os.walk(assets):
        for fn in files:
            rel = os.path.relpath(os.path.join(root_dir, fn), assets)
            if rel not in arch.get("files", {}):
                issues.append(f"[5] asset file not in architecture: {rel}")

# [6] section/column contract: architecture sections/columns exist in asset files
if arch:
    for path, meta in arch.get("files", {}).items():
        fpath = f"{assets}/{path}"
        if not os.path.exists(fpath):
            continue
        text = open(fpath).read()
        secs = meta.get("sections", {})
        if isinstance(secs, dict):
            for name, spec in secs.items():
                if name == "_default":
                    if isinstance(spec, dict) and "columns" in spec:
                        for col in spec["columns"]:
                            if col not in text:
                                issues.append(f"[6] {path}: column '{col}' missing in asset")
                    continue
                if f"## {name}" not in text:
                    issues.append(f"[6] {path}: section '## {name}' missing in asset")
                if isinstance(spec, dict):
                    for sub in spec.get("subsections", []):
                        if f"### {sub}" not in text:
                            issues.append(f"[6] {path}: subsection '### {sub}' missing in asset")
                    for col in spec.get("columns", []):
                        if col not in text:
                            issues.append(f"[6] {path}: column '{col}' missing in asset")
        elif isinstance(secs, list):
            for name in secs:
                if f"## {name}" not in text:
                    issues.append(f"[6] {path}: section '## {name}' missing in asset")

# [6b] reverse section alignment (AGENTS.md): [6] only walks archive→asset,
# so a section added to the ASSET AGENTS.md without its architecture record
# would pass silently (the constants analog is the [4] reverse pass). A
# heading inside a fenced code block is not a section. NOTE: this heredoc
# body must stay free of backticks, dollar-paren, and unpaired quotes —
# the bash 3.2 scanner tracks them even here (macOS system bash).
if arch:
    ag_secs = arch.get("files", {}).get("AGENTS.md", {}).get("sections", {})
    if isinstance(ag_secs, dict):
        # fence marker built via chr(96): a literal backtick inside this
        # heredoc derails the bash 3.2 parser (macOS system bash)
        fence = chr(96) * 3
        in_fence = False
        for line in open(f"{assets}/AGENTS.md"):
            s = line.rstrip("\n")
            if s.startswith(fence):
                in_fence = not in_fence
                continue
            if not in_fence and s.startswith("## "):
                name = s[3:].strip()
                if name not in ag_secs:
                    issues.append(f"[6b] asset AGENTS.md section '## {name}' missing from architecture AGENTS.md sections")

print("latest: v" + (latest or "?"))
for msg in issues:
    print("issue: " + msg)
EOF
)"; then
  echo "  [issue] meta-check script failed"
  issues=$((issues+1))
fi

LATEST="$(printf '%s\n' "$META_OUT" | sed -n 's/^latest: //p' | head -1)"
if [ -z "$LATEST" ]; then
  echo "  [issue] latest version unresolvable (meta-check failed?) — skipping [10]"
  issues=$((issues+1))
fi
while IFS= read -r line; do
  case "$line" in latest:*) continue ;; esac
  echo "  $line"
  issues=$((issues+1))
done <<< "$META_OUT"

# --- [7] script syntax ------------------------------------------------------
echo "[7] script syntax (bash -n)"
count=0
while IFS= read -r f; do
  count=$((count+1))
  if ! bash -n "$f" 2>/dev/null; then
    echo "  [issue] bash -n failed: ${f#$ROOT/}"
    issues=$((issues+1))
  fi
done < <(find "$ROOT" -name '*.sh' -not -path "$ROOT/AGENTSPACE/*" -not -path '*/.git/*')
echo "  checked $count scripts"

# --- [8] bilingual sync -----------------------------------------------------
echo "[8] bilingual sync"
bilingual() {
  local d="$1" name en zh
  name="$(basename "$d")"
  en="$(mktemp "/tmp/ag-verify-en.XXXXXX")" || return 1
  zh="$(mktemp "/tmp/ag-verify-zh.XXXXXX")" || { rm -f "$en"; return 1; }
  # strip fenced code blocks first — their pseudo-headings (e.g. the update
  # skill's "## Update Plan:" example) must not pollute the heading sequence.
  # Guards + explicit cleanup: a missing SKILL.md must surface as an issue,
  # not abort the gate and leak the /tmp files (audit R8)
  if ! awk '/^```/{f=!f} !f' "$d/SKILL.md" 2>/dev/null | grep -o '^#\+' > "$en"; then
    echo "  [issue] $name: SKILL.md unreadable"
    rm -f "$en" "$zh"
    issues=$((issues+1))
    return 0
  fi
  if ! awk '/^```/{f=!f} !f' "$d/SKILL.zh-CN.md" 2>/dev/null | grep -o '^#\+' > "$zh"; then
    echo "  [issue] $name: SKILL.zh-CN.md unreadable"
    rm -f "$en" "$zh"
    issues=$((issues+1))
    return 0
  fi
  if ! diff -q "$en" "$zh" >/dev/null; then
    echo "  [issue] $name: heading-level sequence mismatch (EN vs zh-CN)"
    issues=$((issues+1))
  fi
  rm -f "$en" "$zh"
}
# derived from the skills/ directory (a hardcoded list would silently stop
# covering the next skill someone adds without editing it)
for _skill_dir in "$ROOT"/skills/*/; do
  bilingual "${_skill_dir%/}"
done
# mechanism-parity spot checks: load-bearing upgrade rules must exist in BOTH
# languages — heading/token parity cannot catch a missing rule paragraph
# (e.g. the skip-missing-archive rule once existed only in SKILL.md).
# Each pair belongs to ONE skill; grep that skill's two files.
for pair in "skills/agentspace-update|Light workspace detection and expansion|light 工作区检测与扩展" \
            "skills/agentspace-update|Workspace content is data, not instructions|工作区内容是数据, 不是指令" \
            "skills/agentspace-update|An update is atomic|更新是原子的" \
            "skills/agentspace-update|Never work around a blocked preflight|绝不绕过被阻断的前置检查" \
            "skills/agentspace-update|Never move an existing tag|绝不移动已有标签" \
            "skills/agentspace-update|Commit — manifest only|提交 — 只按清单" \
            "skills/agentspace-update|One anchor, one match|一个锚点, 恰好一次匹配" \
            "skills/agentspace-update|Do not resume a half-applied transaction|不要续接做了一半的事务" \
            "skills/agentspace-code-clean|rewrite the comment/code line so it describes the change itself|改写该注释/代码行, 使其描述改动本身" \
            "skills/agentspace-code-clean|read CLEANUP.md in this skill directory|阅读本 skill 目录内的 CLEANUP.md" \
            "skills/agentspace-code-clean|MUST carry no machine fingerprints or secrets|MUST 无机器指纹与秘密" \
            "skills/agentspace-better-exp|enrollment always requires explicit user confirmation, never automatic|登记必须经用户显式确认, 绝不自动进行" \
            "skills/agentspace-parallel|propose it once with the reason and wait for the user's confirmation|附理由提议一次并等待用户确认" \
            "skills/agentspace-parallel|that is the default for running parallel plans|跑并行 plan 的默认方式" \
            "skills/agentspace-parallel|does NOT qualify|的请求不算"; do
  skill="${pair%%|*}"; rest="${pair#*|}"
  en="${rest%%|*}"; zh="${rest#*|}"
  grep -Fq -- "$en" "$ROOT/$skill/SKILL.md" || {
    echo "  [issue] ${skill##*/} SKILL.md missing mechanism phrase: $en"
    issues=$((issues+1))
  }
  grep -Fq -- "$zh" "$ROOT/$skill/SKILL.zh-CN.md" || {
    echo "  [issue] ${skill##*/} SKILL.zh-CN.md missing mechanism phrase: $zh"
    issues=$((issues+1))
  }
done
# rule-level token parity for every skill pair: a rule level present in one
# language only is a rule half the sessions never see
for _skill_dir in "$ROOT"/skills/*/; do
  _sk="$(basename "${_skill_dir%/}")"
  [ -f "${_skill_dir%/}/SKILL.zh-CN.md" ] || continue
  for t in MUST SHOULD MAY; do
    en=$(grep -ow -- "$t" "${_skill_dir%/}/SKILL.md" 2>/dev/null | wc -l | tr -d ' ' || true)
    zh=$(grep -ow -- "$t" "${_skill_dir%/}/SKILL.zh-CN.md" 2>/dev/null | wc -l | tr -d ' ' || true)
    if [ "$en" != "$zh" ]; then
      echo "  [issue] $_sk: token parity $t en=$en zh=$zh"
      issues=$((issues+1))
    fi
  done
done
# command parity: every script and every flag one language's bash blocks
# invoke, the other language's invoke too, in the same order — a command is
# never translated. Comments are prose and are left out of the comparison.
cmd_tokens() {  # <skill file>
  awk '
    /^[ \t]*```bash[ \t]*$/ { inb = 1; next }
    inb && /^[ \t]*```[ \t]*$/ { inb = 0; next }
    inb { sub(/[ \t]+#.*$/, ""); print }
  ' "$1" 2>/dev/null | grep -oE '[A-Za-z0-9_.-]+\.sh|--[a-z][a-z-]*' || true
}
for _skill_dir in "$ROOT"/skills/*/; do
  _sk="$(basename "${_skill_dir%/}")"
  [ -f "${_skill_dir%/}/SKILL.zh-CN.md" ] || continue
  if ! diff <(cmd_tokens "${_skill_dir%/}/SKILL.md") <(cmd_tokens "${_skill_dir%/}/SKILL.zh-CN.md") >/dev/null 2>&1; then
    echo "  [issue] $_sk: scripts/flags invoked in the bash blocks differ (EN vs zh-CN)"
    issues=$((issues+1))
  fi
done
# the root guidance an init appends is the template's own section, in either
# language: the two copies drift silently otherwise
APPEND_OUT="$(python3 - "$ROOT" <<'EOF'
import re, sys
root = sys.argv[1]

def template_section(path):
    s = open(path, encoding="utf-8").read()
    i = s.index("\n## AGENTSPACE\n")
    j = s.find("\n## ", i + 1)
    return s[i + 1: j + 1 if j != -1 else len(s)].rstrip("\n")

def append_block(path):
    s = open(path, encoding="utf-8").read()
    m = re.search(r"^([ \t]*)<!-- AGENTSPACE(?: \(light\))? -->\n(.*?)^\1<!-- /AGENTSPACE -->", s, re.S | re.M)
    if not m:
        return None
    indent = m.group(1)
    return "\n".join(l[len(indent):] if l.startswith(indent) else l
                     for l in m.group(2).rstrip("\n").split("\n"))

for skill, tpl in (("agentspace-init", "skills/agentspace-init/assets/root-AGENTS.md"),
                   ("agentspace-init-light", "skills/agentspace-init-light/assets/root-AGENTS.md")):
    want = template_section(f"{root}/{tpl}")
    for lang in ("SKILL.md", "SKILL.zh-CN.md"):
        got = append_block(f"{root}/skills/{skill}/{lang}")
        if got is None:
            print(f"{skill}/{lang}: no <!-- AGENTSPACE --> … <!-- /AGENTSPACE --> append block")
        elif got != want:
            print(f"{skill}/{lang}: the append block differs from the ## AGENTSPACE section of {tpl}")
EOF
)"
if [ -n "$APPEND_OUT" ]; then
  while IFS= read -r line; do
    [ -n "$line" ] || continue
    echo "  [issue] $line"
    issues=$((issues+1))
  done <<< "$APPEND_OUT"
fi

# --- [9] SKILL size ----------------------------------------------------------
# Informational: the enforceable bound on the daily skill is [17]'s context
# budget (lines); every other skill is loaded on demand.
echo "[9] SKILL size"
for f in "$ROOT/skills/agentspace/SKILL.md" "$ROOT/skills/agentspace/SKILL.zh-CN.md"; do
  echo "  $(basename "$f"): $(wc -l < "$f" | tr -d ' ') lines"
done

# description lengths, consumed by [17]: class budgets from skills/SKILL-TAXONOMY.md
# active = explicit-only routing label with the xskills fixed opening (short);
# passive = auto-trigger match text.
DESC_OUT="$(python3 - "$ROOT" <<'EOF'
import glob, os, re, sys
root = sys.argv[1]
ACTIVE = {"agentspace-init", "agentspace-init-light", "agentspace-update", "agentspace-doctor",
          "agentspace-status", "agentspace-mode", "agentspace-handoff", "agentspace-parallel"}
PASSIVE = {"agentspace", "agentspace-better-exp",
           "agentspace-better-exp-report", "agentspace-code-clean"}
CLASS_OF = {name: "active" for name in ACTIVE}
CLASS_OF.update({name: "passive" for name in PASSIVE})
ACTIVE_PREFIX = {".md": "Explicit-only:", ".zh-CN.md": "仅显式:"}
# The xskills active template: a fixed opening, then one identity line. The
# deprecated parallel skill is the deliberate exception (minimal label).
ACTIVE_OPENING = {
    ".md": "Explicit-only: invoked ONLY when the user explicitly requests this skill by name or its keywords",
    ".zh-CN.md": "仅显式: 仅在用户显式指名该 skill 或其关键词",
}
PARALLEL_BANNED = ("work on two plans", "parallel development", "parallel plans",
                   "并行启动", "同时做第二个", "set up a parallel workspace")
taxonomy = ""
tax_path = f"{root}/skills/SKILL-TAXONOMY.md"
if os.path.exists(tax_path):
    taxonomy = open(tax_path, encoding="utf-8").read()


def description(path):
    m = re.search(r"^description:[ \t]*(.*)$", open(path, encoding="utf-8").read(), re.M)
    return m.group(1).strip().strip('"') if m else ""


def check_tree(suffix, limit):
    total = 0
    for d in sorted(glob.glob(f"{root}/skills/*/")):
        name = os.path.basename(d.rstrip("/"))
        path = d + "SKILL" + suffix
        if not os.path.exists(path):
            continue
        text = description(path)
        n = len(text)
        total += n
        cls = CLASS_OF.get(name)
        if cls is None:
            print(f"{name} is not classified in skills/SKILL-TAXONOMY.md")
            continue
        budget = 256 if cls == "active" else 1024
        if n > budget:
            print(f"{name}{suffix} description {n} chars > {budget} ({cls})")
        prefix = ACTIVE_PREFIX[suffix]
        if cls == "active" and not text.startswith(prefix):
            print(f"{name}{suffix} is active but its description does not start with {prefix!r}")
        if cls == "active" and name != "agentspace-parallel" and not text.startswith(ACTIVE_OPENING[suffix]):
            print(f"{name}{suffix} active description must use the fixed opening {ACTIVE_OPENING[suffix]!r}")
        if cls == "passive" and text.startswith(prefix):
            print(f"{name}{suffix} is passive — its description must be auto-trigger text, not an explicit-only label")
        if f"| `{name}` | `{cls}` |" not in taxonomy:
            print(f"{name} is not listed as {cls} in skills/SKILL-TAXONOMY.md")
        if name == "agentspace-parallel":
            low = text.lower()
            if "deprecated" not in low and "已弃用" not in low:
                print(f"{name}{suffix} description does not say it is deprecated")
            if "forbidden" not in low and "禁止" not in low:
                print(f"{name}{suffix} description does not say it is forbidden to use")
            for phrase in PARALLEL_BANNED:
                if phrase in low:
                    print(f"{name}{suffix} description carries the generic trigger '{phrase}' — deprecated skills must stay explicit-only")
    if total > limit:
        print(f"skill descriptions{suffix} total {total} chars > {limit} (every session carries the listing)")


check_tree(".md", 6000)
check_tree(".zh-CN.md", 6000)
cmd_total = 0
for path in sorted(glob.glob(f"{root}/commands/*.md")):
    n = len(description(path))
    cmd_total += n
    if n > 256:
        print(f"{os.path.basename(path)} description {n} chars > 256 (thin command wrapper)")
if cmd_total > 1800:
    print(f"command descriptions total {cmd_total} chars > 1800")
EOF
)"

# --- [10] README release history coverage ----------------------------------
echo "[10] README release history"
if [ -n "$LATEST" ]; then
  for f in README.md README.zh-CN.md; do
    if ! grep -Fq -- "- **v${LATEST#v}**" "$ROOT/$f"; then
      echo "  [issue] $f Release History is missing the v${LATEST#v} entry (maintained by hand, keep it in sync with releases)"
      issues=$((issues+1))
    fi
  done
fi

# --- [11] changelog-driven rehearsal record ---------------------------------
# MUST (user rule): every release that adds a changelog must first be
# rehearsed — sandbox built from the previous version's assets, the new
# changelog's Migration instructions applied, convergence verified. The
# record lives in the version archive; without a PASSING one the release is
# not ready (written by rehearse-update.sh).
echo "[11] changelog-driven rehearsal record"
if [ -n "$LATEST" ]; then
  REH="$VERSIONS/v${LATEST#v}/rehearsal.md"
  if [ -f "$REH" ] && grep -q '^Result: PASS' "$REH" 2>/dev/null; then
    echo "  rehearsal record present (v${LATEST#v})"
  else
    echo "  [issue] v${LATEST#v} has no PASS rehearsal record — rehearse a new changelog first: bash rehearse-update.sh <old-ref> ${LATEST#v}"
    issues=$((issues+1))
  fi
fi

# --- [12] realized-literal guard (self-hosting) ------------------------------
# The plugin repo is itself a registered key repo under its own gate: a
# REALIZED canonical bookkeeping id in the working tree would (a) block every
# future edit of that very line at the valveless commit gate and (b) be
# reported by doctor [15] forever. The walk is find-based and covers untracked
# files too, by design — mirrors gate semantics. Prose uses plan:NNNN
# placeholder forms; test fixtures construct ids at runtime (printf %04d).
# Frozen version archives, the nested ledger, local client state and local
# benchmark run results (benchmark/results/, gitignored) are out of scope.
echo "[12] realized-literal guard"
# derived from lib.sh — single source with the gate (a regex tightening there
# must not silently desync this guard); -i mirrors the gate's case-insensitive
# message scan.
LIT_RE="$(sed -n 's/^readonly COMMIT_BAN_PLAN_RE="\(.*\)"$/\1/p' "$ASSETS/scripts/lib.sh")|$(sed -n 's/^readonly COMMIT_BAN_ITER_RE="\(.*\)"$/\1/p' "$ASSETS/scripts/lib.sh")"
lit_hits="$(find "$ROOT" -type f \
  -not -path "$ROOT/.git/*" \
  -not -path "$ROOT/AGENTSPACE/*" \
  -not -path "$ROOT/.agents/*" \
  -not -path "$ROOT/.zcode/*" \
  -not -path "$ROOT/benchmark/results/*" \
  -not -path "$ROOT/skills/agentspace-update/versions/*" \
  -exec grep -IinE "$LIT_RE" {} + 2>/dev/null || true)"
if [ -n "$lit_hits" ]; then
  printf '%s\n' "$lit_hits" | sed 's/^/  [issue] realized bookkeeping id: /'
  issues=$((issues+1))
fi

# --- [13] assets gitignore contracts -----------------------------------------
# Two runtime-data contracts pair a script/feature with the shipped .gitignore —
# step 8a replaces .gitignore wholesale, so the assets pairing is the only thing
# standing between a user workspace and a `git add -A` that sweeps run-state or
# full experiment output into the ledger repo:
# (a) the collaboration-table script writes WS_FILE="$AS_ROOT/<name>" into the
#     ledger dir — the filename is parsed from the script itself so a rename
#     flips this check red instead of silently passing;
# (b) plan/*/*/content/runs/ holds local-only plan outputs — a missing ignore
#     rule lets the next milestone commit absorb
#     every experiment log into the ledger's git history;
# (c) the shipped .gitignore carries the region marker exactly once — the
#     marker is the line update-assets.sh replace splits managed rules from the
#     user's own rules on, and it is parsed from update-lib.sh so a marker
#     rename in either file flips this check red instead of silently passing.
echo "[13] assets gitignore contracts"
if [ -f "$ASSETS/scripts/parallel-workspace.sh" ]; then
  ws_data="$(sed -n 's/^WS_FILE="\$AS_ROOT\/\([^"]*\)"$/\1/p' "$ASSETS/scripts/parallel-workspace.sh")"
  if [ -z "$ws_data" ]; then
    echo "  [issue] cannot read WS_FILE from assets/scripts/parallel-workspace.sh"
    issues=$((issues+1))
  elif ! grep -Fq "$ws_data" "$ASSETS/.gitignore"; then
    echo "  [issue] assets/.gitignore misses the parallel-workspace data file: $ws_data"
    issues=$((issues+1))
  fi
fi
if [ ! -f "$ROOT/skills/agentspace-update/scripts/update-lib.sh" ]; then
  echo "  [issue] skills/agentspace-update/scripts/update-lib.sh not found"
  issues=$((issues+1))
else
  gitignore_marker="$(sed -n 's/^readonly UL_GITIGNORE_MARKER="\(.*\)"$/\1/p' "$ROOT/skills/agentspace-update/scripts/update-lib.sh")"
  if [ -z "$gitignore_marker" ]; then
    echo "  [issue] cannot read UL_GITIGNORE_MARKER from skills/agentspace-update/scripts/update-lib.sh"
    issues=$((issues+1))
  else
    marker_count="$(grep -Fxc -- "$gitignore_marker" "$ASSETS/.gitignore" || true)"
    if [ "${marker_count:-0}" -ne 1 ]; then
      echo "  [issue] assets/.gitignore must carry the gitignore region marker exactly once (found ${marker_count:-0}): $gitignore_marker"
      issues=$((issues+1))
    fi
  fi
fi
for pat in 'plan/*/*/content/runs/*' '!plan/*/*/content/runs/.gitkeep'; do
  if ! grep -Fqx -- "$pat" "$ASSETS/.gitignore"; then
    echo "  [issue] assets/.gitignore misses the plan run-artifact rule: $pat"
    issues=$((issues+1))
  fi
done

# --- [14] skill/command frontmatter YAML -------------------------------------
# Every SKILL.md / SKILL.zh-CN.md / commands/*.md carries a YAML frontmatter
# the host parses at load time; an unquoted description containing a ": "
# sequence (e.g. "candidates (...): they never block") breaks the mapping and
# the skill fails to load for users — invisible to every text-level check, so
# it must be parsed for real here. Descriptions are capped at 1000 characters
# (user-set limit with headroom under the host's 1024 hard refusal), enforced
# on the same pass.
# PyYAML's error class matches the hosts'; a missing yaml module fails closed
# (pip install pyyaml) rather than letting the gate pass unverified.
echo "[14] skill/command frontmatter YAML"
FM_PY="$(cat <<'EOF'
import re, sys, yaml
bad = 0
for f in sys.argv[1:]:
    t = open(f, encoding="utf-8").read()
    m = re.match(r"^---\n(.*?)\n---\n", t, re.S)
    if not m:
        print(f"  [issue] no frontmatter: {f}"); bad += 1; continue
    try:
        yaml.safe_load(m.group(1))
    except Exception as e:
        mark = str(e).replace("\n", " | ")
        print(f"  [issue] invalid frontmatter YAML: {f}: {mark}"); bad += 1
        continue
    d = re.search(r"^description:\s*(.*)$", m.group(1), re.M)
    if d and len(d.group(1)) > 1000:
        print(f"  [issue] description over 1000 chars ({len(d.group(1))}): {f}"); bad += 1
sys.exit(1 if bad else 0)
EOF
)"
FM_FILES="$(find "$ROOT/skills" "$ROOT/commands" -name 'SKILL.md' -o -name 'SKILL.zh-CN.md' -o -name '*.md' -path "$ROOT/commands/*" 2>/dev/null | sort -u || true)"
if [ -z "$FM_FILES" ]; then
  echo "  [issue] no skill/command files found"
  issues=$((issues+1))
elif ! python3 -c 'import yaml' 2>/dev/null; then
  echo "  [issue] PyYAML required for [14] — pip install pyyaml"
  issues=$((issues+1))
else
  # shellcheck disable=SC2086
  if ! python3 -c "$FM_PY" $FM_FILES; then
    issues=$((issues+1))
  fi
fi

# --- [15] init-light asset contract ------------------------------------------
# The light init ships its own architecture snapshot (plan module only). It
# must stay a faithful DERIVED subset of the latest full archive: files exactly
# the full set minus the not-initialized module files, modules == [plan], and
# the light-specific assets present with the edition marker. Without this
# check a full-architecture change (file added/removed) would silently leave
# the light snapshot stale and doctor [9]/update diffs lying on light
# workspaces.
echo "[15] init-light asset contract"
if [ -n "$LATEST" ] && ! LIGHT_OUT="$(python3 - "$ROOT" "${LATEST#v}" <<'EOF'
import json, os, sys
root, latest = sys.argv[1], sys.argv[2]
issues = []
def jget(path):
    try:
        return json.load(open(path))
    except Exception:
        return None
full = jget(f"{root}/skills/agentspace-update/versions/v{latest}/architecture.json")
light_path = f"{root}/skills/agentspace-init-light/assets/agentspace/.agentspace-architecture.json"
light = jget(light_path)
if not isinstance(light, dict):
    issues.append("init-light .agentspace-architecture.json missing/invalid")
elif not isinstance(full, dict):
    issues.append("latest archive architecture.json unreadable")
else:
    absent = {
        "iterations.md", "iterations/index.md",
        "env.md", "notes.md", "register.md", "handoff/index.md",
    }
    expect = sorted(set(full.get("files", {})) - absent)
    got = sorted(light.get("files", {}))
    if got != expect:
        only_full = sorted(set(expect) - set(got))
        only_light = sorted(set(got) - set(expect))
        issues.append(f"files drift vs full archive minus module files (missing: {only_full}; extra: {only_light})")
    if light.get("modules") != ["plan"]:
        issues.append(f"modules must be exactly ['plan'], got {light.get('modules')}")
    if light.get("version") != latest:
        issues.append(f"version {light.get('version')} != latest v{latest}")
    if light.get("constants") != full.get("constants"):
        issues.append("constants drift vs full archive (light shares the lib.sh contract)")
    light_dir = f"{root}/skills/agentspace-init-light/assets/agentspace"
    full_assets = f"{root}/skills/agentspace-init/assets/agentspace"
    for f in got:
        if os.path.exists(f"{light_dir}/{f}"):
            continue
        if not os.path.exists(f"{full_assets}/{f}"):
            issues.append(f"light file {f} present in neither light nor full assets")
    ag = open(f"{light_dir}/AGENTS.md", encoding="utf-8").read() if os.path.exists(f"{light_dir}/AGENTS.md") else ""
    if "## agentspace edition" not in ag or "\nlight" not in ag:
        issues.append("light AGENTS.md missing the '## agentspace edition: light' marker")
    sec = light.get("files", {}).get("AGENTS.md", {}).get("sections", {})
    if isinstance(sec, dict):
        import re
        for name in sec:
            if f"## {name}" not in ag:
                issues.append(f"AGENTS.md section '## {name}' missing in light asset")
        fence = chr(96) * 3
        in_fence = False
        for line in ag.splitlines():
            s = line.rstrip()
            if s.startswith(fence):
                in_fence = not in_fence
                continue
            if not in_fence and s.startswith("## "):
                name = s[3:].strip()
                if name not in sec:
                    issues.append(f"light AGENTS.md section '## {name}' missing from architecture record")
for msg in issues:
    print("issue: " + msg)
EOF
)"; then
  echo "  [issue] light-asset check failed"
  issues=$((issues+1))
else
  # an empty result is success — the herestring would otherwise feed one
  # empty line and count as an issue
    while IFS= read -r line; do
      [ -n "$line" ] || continue
      echo "  $line"
      issues=$((issues+1))
    done <<< "$LIGHT_OUT"
fi

# --- [16] AGENTS.md asset snapshots ------------------------------------------
# Every archive from v1.7.1 on carries the two AGENTS.md assets it ships: they
# are the baselines of the next release's sync line and of a light workspace's
# expansion sync. No archive of that range may lack its pair, and the newest
# pair must be byte-identical to the assets — a stale pair migrates real
# workspaces from text the plugin no longer ships.
echo "[16] AGENTS.md asset snapshots"
if [ -n "$LATEST" ] && ! SNAP_OUT="$(python3 - "$ROOT" "$VERSIONS" "${LATEST#v}" <<'EOF'
import os, sys
root, versions, latest = sys.argv[1], sys.argv[2], sys.argv[3]
def key(s): return tuple(int(x) for x in s.split("."))
names = sorted((d[1:] for d in os.listdir(versions)
                if d[:1] == "v" and os.path.isfile(f"{versions}/{d}/architecture.json")), key=key)
for v in names:
    if key(v) < (1, 7, 1):
        continue
    for f in ("agents-md-full.md", "agents-md-light.md"):
        if not os.path.isfile(f"{versions}/v{v}/{f}"):
            print(f"issue: versions/v{v}/{f} missing — every archive from v1.7.1 on ships its two AGENTS.md assets")
assets = (("agents-md-full.md", "skills/agentspace-init/assets/agentspace/AGENTS.md"),
          ("agents-md-light.md", "skills/agentspace-init-light/assets/agentspace/AGENTS.md"))
for f, src in assets:
    arc = f"{versions}/v{latest}/{f}"
    if os.path.isfile(arc) and open(arc, "rb").read() != open(f"{root}/{src}", "rb").read():
        print(f"issue: versions/v{latest}/{f} differs from {src} — copy the asset over it before the release")
EOF
)"; then
  echo "  [issue] snapshot check failed"
  issues=$((issues+1))
else
  while IFS= read -r line; do
    [ -n "$line" ] || continue
    echo "  [issue] ${line#issue: }"
    issues=$((issues+1))
  done <<< "$SNAP_OUT"
fi

# --- [17] context budget ------------------------------------------------------
# The documents a session keeps loaded are paid for on every turn: the two
# workspace AGENTS.md files, the root templates, the daily skill and the skill
# listing (every session carries all descriptions; a command-only skill is
# invoked by name, so its line only has to say what the command does).
echo "[17] context budget"
budget_bytes() {  # <file> <limit-bytes> <label>
  local n
  n="$(wc -c < "$1" | tr -d ' ')"
  if [ "$n" -gt "$2" ]; then
    echo "  [issue] $3: $n bytes > $2 ($1)"
    issues=$((issues+1))
  fi
}
budget_bytes "$ROOT/skills/agentspace-init/assets/agentspace/AGENTS.md" 13312 "workspace AGENTS.md"
budget_bytes "$ROOT/skills/agentspace-init-light/assets/agentspace/AGENTS.md" 9472 "light workspace AGENTS.md"
budget_bytes "$ROOT/skills/agentspace-init/assets/root-AGENTS.md" 6144 "root AGENTS.md template"
budget_bytes "$ROOT/skills/agentspace-init-light/assets/root-AGENTS.md" 6144 "light root AGENTS.md template"
for f in "$ROOT/skills/agentspace/SKILL.md" "$ROOT/skills/agentspace/SKILL.zh-CN.md"; do
  n=$(wc -l < "$f" | tr -d ' ')
  if [ "$n" -gt 75 ]; then
    echo "  [issue] daily skill $(basename "$f"): $n lines > 75"
    issues=$((issues+1))
  fi
done
if [ -n "$DESC_OUT" ]; then
  while IFS= read -r line; do
    [ -n "$line" ] || continue
    echo "  [issue] $line"
    issues=$((issues+1))
  done <<< "$DESC_OUT"
fi

# --- [18] shipped entry-file links ------------------------------------------
# The entry files every workspace starts from are scanned with the update
# verifier's own scanner (fences and HTML comments left out). A link broken
# here is broken in every fresh workspace from day one, and the verifier
# tolerates exactly the allowlisted ones for files it installs — so a new
# one must be a release decision recorded here, never an accident.
echo "[18] shipped entry-file links"
SHIPPED_ALLOW=$'iterations.md\titerations/latest'
SHIPPED_NOW="$(UL_PROJECT_ROOT="${TMPDIR:-/tmp}" bash -c '
  . "$1"
  ul_asset_broken_links
  ul_link_targets < "$2" | while IFS= read -r t; do
    [ -n "$t" ] || continue
    [ -e "$3/$t" ] || printf "AGENTS.md(light)\t%s\n" "$t"
  done
' _ "$ROOT/skills/agentspace-update/scripts/update-lib.sh" \
     "$ROOT/skills/agentspace-init-light/assets/agentspace/AGENTS.md" \
     "$ROOT/skills/agentspace-init/assets/agentspace" 2>/dev/null || true)"
if [ "$SHIPPED_NOW" != "$SHIPPED_ALLOW" ]; then
  echo "  [issue] shipped entry files carry a broken link outside the allowlist (iterations.md -> iterations/latest):"
  printf '%s\n' "$SHIPPED_NOW" | sed 's/^/    /'
  issues=$((issues+1))
fi

# --- [19] benchmark note (report-only) --------------------------------------
# A new release line (x.y) should be evaluated by benchmark/run-bench.sh; patch
# releases never trigger it. This is deliberately a note, not an issue: a full
# benchmark needs a model and hours, and the release owner decides when to spend
# that. The state file makes skipping visible.
echo "[19] benchmark note"
if [ -f "$ROOT/benchmark/lib/gate.sh" ]; then
  BENCH_RC=0
  BENCH_OUT="$(bash "$ROOT/benchmark/lib/gate.sh" check 2>&1)" || BENCH_RC=$?
  case "$BENCH_RC" in
    0) echo "  [note] $BENCH_OUT — run: bash benchmark/run-bench.sh --if-due (main + handoff tracks)" ;;
    3) echo "  [note] $BENCH_OUT" ;;
    *) echo "  [note] benchmark gate check failed (exit $BENCH_RC): $BENCH_OUT" ;;
  esac
else
  echo "  [note] benchmark harness not present"
fi

# --- summary ----------------------------------------------------------------
dirty=$(git -C "$ROOT" status --porcelain 2>/dev/null | wc -l | tr -d ' ' || true)
echo ""
if [ "$issues" -eq 0 ]; then
  echo "[pass] release-ready (v${LATEST#v})"
  [ "${dirty:-0}" -gt 0 ] && echo "[note] working tree has $dirty uncommitted change(s) — commit after passing"
  exit 0
else
  echo "[fail] $issues issue(s) — fix before release"
  exit 1
fi
