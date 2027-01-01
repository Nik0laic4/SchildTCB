#!/usr/bin/env bash
# Proof-project CI gate (Ф2): every prove_*.gpr must be wired into CI.
# A prove_*.gpr created without a CI step would regress silently; this fails if
# the project's stem is not referenced anywhere in the CI workflows or scripts.
set -euo pipefail
ROOT_DIR="$(cd "$(dirname "$0")/.." && pwd)"
REPO_ROOT="$(cd "$ROOT_DIR/../.." && pwd)"

viol=0
for gpr in "$ROOT_DIR"/prove_*.gpr; do
    [ -e "$gpr" ] || continue
    stem="$(basename "$gpr" .gpr)"            # prove_fs.gpr -> prove_fs
    if ! grep -rq "$stem" "$REPO_ROOT/.github/workflows/" "$ROOT_DIR/scripts/" 2>/dev/null; then
        echo "PROOF-CI VIOLATION: $stem.gpr not referenced in CI workflows or scripts"
        viol=$((viol + 1))
    fi
done

echo "check_proof_ci: $viol violations"
exit "$viol"
