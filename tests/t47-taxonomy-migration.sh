#!/usr/bin/env bash
# t47: v2 plan schema/template registry — templates and validator schema stay
# aligned, exact content categories are declared, and optional docs are
# allow-listed through the generator.
set -euo pipefail
. "$(dirname "$0")/lib.sh"

python3 - "$REPO" <<'PY'
import json
import re
import sys
from pathlib import Path

root = Path(sys.argv[1])
assets = root / "skills/agentspace-init/assets/agentspace"
schema = json.loads((assets / "templates/plan-schema.json").read_text())
assert schema["schema"] == "agentspace.plan-schema/v2"
assert [c["name"] for c in schema["content_categories"]] == ["config", "examples", "research", "reports", "runs"]
assert set(schema["kinds"]) == {"dev-plan", "exp-plan", "research-plan"}

def headings(path):
    return [line[3:].strip() for line in path.read_text().splitlines() if line.startswith("## ")]

for kind, meta in schema["kinds"].items():
    for prefix, key in (("", "plan_template"), ("", "progress_template"), ("", "report_template")):
        path = assets / "templates" / meta[key]
        assert path.is_file(), path
    assert headings(assets / "templates" / meta["plan_template"]) == meta["plan_sections"]
    assert headings(assets / "templates" / meta["progress_template"]) == meta["progress_sections"]
    assert headings(assets / "templates" / meta["report_template"]) == meta["report_sections"]

for name, meta in schema["optional_docs"].items():
    if "sections" in meta:
        path = assets / "templates" / meta["template"]
        assert path.is_file(), path
        assert headings(path) == meta["sections"]
assert headings(assets / "templates/plan-content-index.md") == schema["content_index_sections"]
PY

SB="$(build_sandbox t47)"
WS="$SB/AGENTSPACE"
make_plan_ready "$WS" "schema dev plan" dev
DEV_PKG="$READY_PLAN_PKG"
make_plan_ready "$WS" "schema exp plan" exp
EXP_PKG="$READY_PLAN_PKG"
[ -f "$EXP_PKG/report.md" ] || fail "exp-plan must start with report.md"
bash "$WS/scripts/add-plan-doc.sh" 1 design >/dev/null
[ -f "$DEV_PKG/design.md" ] || fail "add-plan-doc did not create design.md"
assert_fails bash "$WS/scripts/add-plan-doc.sh" 1 design
assert_fails bash "$WS/scripts/add-plan-doc.sh" 1 arbitrary

rm -rf "$SB"
echo "PASS t47"
