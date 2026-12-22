#!/usr/bin/env bash
# t13: v2 clean-break contract — the 1.x archive chain remains readable, while
# v2.0.0 explicitly refuses cross-major migration and ships no exp/base-plan
# modules or scripts.
set -euo pipefail
. "$(dirname "$0")/lib.sh"

python3 - "$REPO" <<'PY'
import json
import os
import sys
from pathlib import Path

root = Path(sys.argv[1])
versions = root / "skills/agentspace-update/versions"
names = sorted(
    (p.name for p in versions.iterdir() if p.is_dir() and p.name.startswith("v")),
    key=lambda n: tuple(int(x) for x in n[1:].split(".")),
)
idx_v2 = names.index("v2.0.0")
assert idx_v2 >= 1 and names[idx_v2 - 1] == "v1.10.0", names[-4:]
for name in names[:-1]:
    assert (versions / name / "architecture.json").is_file(), name
    assert (versions / name / "CHANGELOG.md").is_file(), name

v2 = versions / "v2.0.0"
changelog = (v2 / "CHANGELOG.md").read_text(encoding="utf-8")
assert "Upgrade from v1.10.0" in changelog
assert "not supported" in changelog.lower() or "refused" in changelog.lower()
arch = json.loads((v2 / "architecture.json").read_text())
assert "exp" not in arch["modules"]
for forbidden in (
    "exp.md", "exp/index.md", "plan/base", "templates/base-plan.md",
    "scripts/new-exp.sh", "scripts/new-base-plan.sh",
):
    assert forbidden not in arch["files"], forbidden
assert "scripts/plan-check.py" in arch["files"]
assert "templates/plan-schema.json" in arch["files"]
PY

echo "PASS t13"
