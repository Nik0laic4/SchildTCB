#!/usr/bin/env bash
# Witness-honesty gate (Ф1 / AGENT_RULES §3.11): a `witness` string must either
# be marked "planned"/"not run" (not yet executed), or reference an artifact that
# actually exists in the repo.
#
# Hard rules:
#   1. a witness naming a file/path (extension or slash) not in git → FAIL;
#   2. a witness claiming a crash/power-cut/injection/harness test WITHOUT the
#      "planned/not run" marker → FAIL (the Ф1 false-claim class).
set -euo pipefail
ROOT_DIR="$(cd "$(dirname "$0")/.." && pwd)"
REPO_ROOT="$(cd "$ROOT_DIR/../.." && pwd)"
MANIFEST="$ROOT_DIR/src/tier_manifest.toml"

[ -f "$MANIFEST" ] || { echo "ERROR: missing $MANIFEST" >&2; exit 2; }

python3 - "$MANIFEST" "$REPO_ROOT" <<'PYEOF'
import sys, subprocess, tomllib
manifest, root = sys.argv[1], sys.argv[2]
m = tomllib.load(open(manifest, 'rb'))

witnesses = []
for tier in ('tier_a', 'tier_b'):
    u = m.get(tier, {}).get('units', {})
    if isinstance(u, dict):
        for name, body in u.items():
            if isinstance(body, dict) and body.get('witness'):
                witnesses.append((name, body['witness']))

try:
    tracked = set(subprocess.check_output(['git', '-C', root, 'ls-files', '--full-name'], text=True).splitlines())
except Exception:
    tracked = set()

import re
CLAIM_RE = re.compile(r'power[- ]cut|injection|crash[- ]injection|harness', re.I)
FILE_RE = re.compile(r'[\w./-]+\.(?:sh|py|adb|ads|c|S|h|toml|json|gpr|md|yml|yaml|rsp|txt)\b')

viol = 0
for name, w in witnesses:
    low = w.lower()
    if 'planned' in low or 'not run' in low:
        continue  # honest marker: not yet executed
    if CLAIM_RE.search(w):
        print(f"WITNESS VIOLATION: {name} claims '{w[:70]}' but lacks 'planned/not run' marker")
        viol += 1
        continue
    for fn in FILE_RE.findall(w):
        if any(t.endswith('/' + fn) or t == fn for t in tracked):
            continue
        print(f"WITNESS VIOLATION: {name} references '{fn}' which is not in the repo")
        viol += 1

print(f"check_witness: {viol} violations")
sys.exit(1 if viol else 0)
PYEOF
