#!/usr/bin/env bash
# t41: v2.2.0 removal contract — agentspace-parallel skill and workspace
# parallel-workspace.sh are removed from plugin assets, taxonomy, manifests
# and architecture inventories; legacy gitignore key stays in update-lib's
# legacy catalog (so step 8a strips it) while absent from new managed rules;
# native worktree parallel rules remain in workspace AGENTS.md.
set -euo pipefail
. "$(dirname "$0")/lib.sh"

ASSETS="$REPO/skills/agentspace-init/assets/agentspace"
[ ! -d "$REPO/skills/agentspace-parallel" ] || fail "agentspace-parallel skill dir still exists"
[ ! -e "$ASSETS/scripts/parallel-workspace.sh" ] || fail "parallel-workspace.sh still in assets"
assert_contains "$ASSETS/.gitignore" ".agentspace-parallel-workspace.txt"
assert_contains "$REPO/skills/agentspace-update/scripts/update-lib.sh" ".agentspace-parallel-workspace.txt"
assert_not_contains "$REPO/skills/SKILL-TAXONOMY.md" "agentspace-parallel"

python3 - "$REPO" <<'PYEOF'
import json
import sys
from pathlib import Path
root = Path(sys.argv[1])
for rel in (
    "skills/agentspace-init/assets/agentspace/.agentspace-architecture.json",
    "skills/agentspace-init-light/assets/agentspace/.agentspace-architecture.json",
):
    d = json.loads((root / rel).read_text())
    assert "scripts/parallel-workspace.sh" not in d["files"], f"{rel} still lists parallel-workspace.sh"
for rel in (".zcode-plugin/plugin.json", ".codex-plugin/plugin.json", "kimi.plugin.json", "marketplace.json"):
    assert "agentspace-parallel" not in (root / rel).read_text(), f"{rel} still mentions agentspace-parallel"
for skill_md in list(root.glob("skills/*/SKILL.md")) + list(root.glob("skills/*/SKILL.zh-CN.md")):
    assert "agentspace-parallel" not in skill_md.read_text(), f"{skill_md} still mentions agentspace-parallel"
PYEOF

for ag in "$ASSETS/AGENTS.md" "$REPO/skills/agentspace-init-light/assets/agentspace/AGENTS.md"; do
  assert_not_contains "$ag" "agentspace-parallel"
  assert_not_contains "$ag" "parallel-workspace.sh"
done
assert_contains "$ASSETS/AGENTS.md" "native worktree feature"
assert_contains "$ASSETS/AGENTS.md" "one squash commit per repo per plan"
assert_not_contains "$ASSETS/AGENTS.md" ".locks/"
assert_contains "$ASSETS/AGENTS.md" "`worktrees/` in its `.gitignore`"
assert_not_contains "$ASSETS/AGENTS.md" "resource-"

SB="$(build_sandbox t41rem)"
assert_ok bash "$SB/AGENTSPACE/scripts/doctor.sh"
rm -rf "$SB"
echo "PASS t41"
