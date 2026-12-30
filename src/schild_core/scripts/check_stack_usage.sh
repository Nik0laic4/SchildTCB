#!/usr/bin/env bash
# =============================================================================
# Schild TCB — static per-function stack-usage gate.
#
# Reads the -fstack-usage `.su` files emitted by build.sh / build_rt.sh and
# reports the top stack consumers; with a threshold argument it also fails if
# any function's *static* stack usage exceeds that many bytes.  Catches the
# T580 class-3 root cause (a 13 KB locals block on a 16 KB task stack) before it
# reaches the boot smoke test.
#
# Usage:
#   check_stack_usage.sh             # report top-N (exit 0)
#   check_stack_usage.sh 65536       # fail if any function > 64 KB
# =============================================================================
set -euo pipefail

THRESHOLD="${1:-0}"   # 0 = report only
ROOT="$(cd "$(dirname "$0")/.." && pwd)"   # src/schild_core
cd "$ROOT"

mapfile -t SU < <(find obj -name '*.su' 2>/dev/null | sort)
if [ "${#SU[@]}" -eq 0 ]; then
  echo "ERROR: no .su files found — build with -fstack-usage first." >&2
  exit 2
fi

TMP="$(mktemp)"
trap 'rm -f "$TMP"' EXIT

# emit: <bytes>\t<function>\t<file>  (static frames only)
for f in "${SU[@]}"; do
  awk -F '\t' -v fn="$(basename "$f")" '
    /[[:space:]]static[[:space:]]*$/ || /[[:space:]]dynamic,bounded[[:space:]]*$/ {
      spec = $1;
      sub(/^[^:]*:[0-9]+:[0-9]+:/, "", spec);
      printf "%d\t%s\t%s\n", $2, spec, fn;
    }
  ' "$f" >> "$TMP"
done

DYNAMIC=0
for f in "${SU[@]}"; do
  DYNAMIC=$(( DYNAMIC + $(grep -c $'dynamic[[:space:]]*$' "$f" 2>/dev/null || true) ))
done

sort -rn "$TMP" > "$TMP.sorted"

echo "== static stack usage, top 15 =="
head -15 "$TMP.sorted" | awk -F '\t' '{ printf "%7d  %-40s  (%s)\n", $1, $2, $3 }'

MAX=$(head -1 "$TMP.sorted" | cut -f1)
MAXN=$(head -1 "$TMP.sorted" | cut -f2)
echo "== max static = $MAX bytes ($MAXN); $DYNAMIC dynamic frame(s) =="
rm -f "$TMP.sorted"

if [ "$THRESHOLD" -gt 0 ]; then
  OVER=$(awk -v th="$THRESHOLD" -F '\t' '$1 > th {n++} END {print n+0}' "$TMP")
  if [ "$OVER" -gt 0 ]; then
    echo "== OVER THRESHOLD ($THRESHOLD bytes) =="
    sort -rn "$TMP" | awk -v th="$THRESHOLD" -F '\t' '$1 > th { printf "  %7d  %s\n", $1, $2 }'
    echo "ERROR: $OVER function(s) exceed the $THRESHOLD-byte threshold"
    exit 1
  fi
fi
