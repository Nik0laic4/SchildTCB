#!/usr/bin/env bash
# Forbidden checks (AGENT_RULES v3.0 section 3) + full-tree scan (stage 0).
#
# Two modes:
#   - staged (default, pre-commit hook): check the staged diff only.
#   - --full (CI): scan every .ads/.adb under src/ for the forbidden patterns.
#
# Match real code, not comments (Ada -- / shell #).
set -euo pipefail

MODE="${1:-staged}"

# ---------------------------------------------------------------------------
# Rule helpers: grep a body of text for forbidden patterns, print + fail.
# ---------------------------------------------------------------------------
FAIL=0

report() {
  local label="$1"; shift
  if [ "$#" -gt 0 ]; then
    echo "FORBIDDEN: $label"
    printf '%s\n' "$@" | head -5
    FAIL=1
  fi
}

# 1. pragma Assume (any form) and the GNATprove suppression aspect Annotate.
forbid_axioms() {
  local text="$1"
  local h
  h=$(printf '%s\n' "$text" | grep -E 'pragma[[:space:]]+Assume([[:space:]]|;|\()' || true)
  report "pragma Assume" $h
  h=$(printf '%s\n' "$text" | grep -E 'Annotate[[:space:]]*=>|Annotate[[:space:]]*\(' || true)
  report "GNATprove Annotate suppression" $h
}

# 2. Vacuous / tautological Post.
forbid_vacuous_post() {
  local text="$1"
  local h
  h=$(printf '%s\n' "$text" | grep -E 'Post[[:space:]]*=>[[:space:]]*(\(?True\)?|False)' || true)
  report "vacuous Post (literal True/False)" $h
  h=$(printf '%s\n' "$text" | grep -E 'Post[[:space:]]*=>.*\bor[[:space:]]+else[[:space:]]+not\b' || true)
  report "Post with 'or else not' (tautology)" $h
}

# 3. SPARK_Mode => Off in a Tier-A file (staged mode: only newly added lines).
# Tier-A units are read from src/tier_manifest.toml (single source of truth).
ALLOWLIST_RE=$(python3 - "$(cd "$(dirname "$0")/.." && pwd)/src/tier_manifest.toml" <<'PYEOF'
import sys, tomllib, re
m = tomllib.load(open(sys.argv[1], 'rb'))
units = m['tier_a']['units'] + m['tier_a'].get('seams', {}).get('units', [])
print('|'.join(re.escape(u) + r'\.(ads|adb)' for u in units))
PYEOF
)

# ---------------------------------------------------------------------------
# Mode dispatch.
# ---------------------------------------------------------------------------
if [ "$MODE" = "--full" ] || [ "$MODE" = "full" ]; then
  SRC_DIR="$(cd "$(dirname "$0")/.." && pwd)/src"
  for f in $(find "$SRC_DIR" -name '*.ads' -o -name '*.adb' | sort); do
    # strip Ada comments before matching so we never flag a comment.
    body=$(sed -E 's/--.*$//' "$f" 2>/dev/null || true)
    forbid_axioms "$body"
    forbid_vacuous_post "$body"
  done
  # On/Off direction rule (Off->On with non-vacuous Pre is a hole).
  if ! python3 "$(dirname "$0")/check_direction.py"; then
    FAIL=1
  fi
  [ "$FAIL" -eq 0 ] && echo "FORBIDDEN CHECK (full tree): PASS"
  exit "$FAIL"
fi

# Staged mode (pre-commit hook).
STAGED=$(git diff --cached --name-only --diff-filter=ACMR 2>/dev/null || true)
[ -z "$STAGED" ] && exit 0

DIFF=$(git diff --cached --no-color -U0 2>/dev/null || true)
[ -z "$DIFF" ] && exit 0

# Ada-pattern rules (pragma Assume, Post, Annotate) apply only to Ada sources.
ADA_STAGED=$(echo "$STAGED" | grep -E '\.(ads|adb)$' || true)
for f in $ADA_STAGED; do
  ADDED=$(git diff --cached -- "$f" 2>/dev/null | grep -E '^\+' | sed -E 's/^\+//; s/--.*$//' || true)
  forbid_axioms "$ADDED"
  forbid_vacuous_post "$ADDED"
done

NEW_TIER_A=$(echo "$STAGED" | grep -E "$ALLOWLIST_RE" || true)
for f in $NEW_TIER_A; do
  H3=$(git diff --cached -- "$f" 2>/dev/null | grep -E '^\+[[:space:]]*SPARK_Mode[[:space:]]*=>[[:space:]]*Off' || true)
  if [ -n "$H3" ]; then
    echo "FORBIDDEN: SPARK_Mode => Off in Tier A: $f"
    FAIL=1
  fi
done

# 4. Gate disabled: "|| true" attached to a gate command, or "set +e"
GATE_KW='(build\.sh|verify\.sh|verify_private\.sh|run_tests\.sh|prove_kernel\.sh|check_build_lists\.sh|build_rt\.sh)'
H4=$(echo "$DIFF" | grep -E "^\+[[:space:]]*[^#].*${GATE_KW}.*\|\|[[:space:]]*true" || true)
H4B=$(echo "$DIFF" | grep -E '^\+[[:space:]]*set[[:space:]]+\+e' || true)
if [ -n "$H4" ] || [ -n "$H4B" ]; then
  echo "FORBIDDEN: gate disabled (gate cmd || true, or set +e)"
  [ -n "$H4" ] && echo "$H4" | head -3
  [ -n "$H4B" ] && echo "$H4B" | head -3
  FAIL=1
fi

# 5. Test deletion (WARN only)
REMOVED=$(echo "$DIFF" | grep -cE '^\-.*(pragma[[:space:]]+Assert|assert\(|TEST\()' || true)
[ "$REMOVED" -gt 0 ] && echo "WARN: $REMOVED test/assert lines removed"

[ "$FAIL" -eq 0 ] && echo "FORBIDDEN CHECK: PASS"
exit "$FAIL"
