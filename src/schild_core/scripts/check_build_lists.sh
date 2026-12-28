#!/usr/bin/env bash
# H68a: verify build_rt.sh compile vs link lists are consistent.
# Catches H67-class regressions (add module, forget one of two lists).
set -euo pipefail
RT="$(cd "$(dirname "$0")/.." && pwd)/tools/sel4/build_rt.sh"
[ -f "$RT" ] || { echo "ERROR: $RT not found"; exit 1; }

ADA_SRC=$(awk '/^for src in /,/; do$/' "$RT" \
  | sed '1s/^for src in //; $s/; do$//' | tr ' ' '\n' | grep -v '^$' || true)
ADA_SPEC=$(awk '/^for spec in /,/; do$/' "$RT" \
  | grep -vE '^for spec|; do' | sed 's/^ *//; s/ *\\$//; s/ *$//' \
  | grep -v '^$' | sed 's|.*/||' || true)
EXPLICIT=$(grep -oE '\-o "\$OBJ/[a-z_0-9]+\.o"' "$RT" \
  | sed -E 's/.*\$OBJ\/([a-z_0-9]+)\.o"/\1/' || true)
LINK=$(grep -oE '^\s+"\$OBJ/[a-z_0-9]+\.o"' "$RT" \
  | sed -E 's/^\s+"\$OBJ\/([a-z_0-9]+)\.o"/\1/' || true)

COMPILE=$(printf '%s\n%s\n%s\n' "$ADA_SRC" "$ADA_SPEC" "$EXPLICIT" | sort -u | grep -v '^$')
echo "compile: $(echo "$COMPILE" | wc -l), link: $(echo "$LINK" | wc -l)"

MISSING=""
for n in $COMPILE; do
  echo "$LINK" | grep -qx "$n" || MISSING="$MISSING $n"
done
if [ -n "$MISSING" ]; then
  echo "FAIL: compiled but not linked:$MISSING"
  echo "Fix: add \"\$OBJ/NAME.o\" to link list in build_rt.sh"
  exit 1
fi

EXTRA=""
for n in $LINK; do
  echo "$COMPILE" | grep -qx "$n" || EXTRA="$EXTRA $n"
done
[ -n "$EXTRA" ] && echo "WARN: link-only (spec-only Ada OK):$EXTRA"

echo "PASS: compile/link lists consistent"

# H67/P5 dedup (closed): the byte-identical twin pairs were collapsed to a
# single source each — schild_passive_dispatcher / schild_token_bucket /
# schild_badge_epoch now live only in src/02_security/, and schild_ipc_mr /
# schild_ipc_mr_c only in src/common/.  The tools/sel4/src mirrors were
# deleted and build_rt.sh resolves them via -I, so no sync check is needed.

# R3 gate: the Schild_Platform_Config constants live only in hal/<plat>/.
# Check the Ada hex literals (the provable layer); the C trusted seams (raw
# outb/MMIO addresses in hw_io.c / runtime_stubs.c) are exempt — R5 keeps the
# physical device access in the seam, only the configuration lives in hal/.
# Scope to the src/schild_core tree (not the CWD), so worktrees/checkouts
# elsewhere in the repo do not leak into the scan.
HALROOT="$(cd "$(dirname "$0")/.." && pwd)"
for v in 16#03F8# 16#0900_0000# 16#580000#; do
  hits=$(grep -rn "$v" --include='*.ads' --include='*.adb' "$HALROOT" 2>/dev/null \
    | grep -v '/obj/' | grep -v '/hal/' || true)
  if [ -n "$hits" ]; then
    echo "FAIL: platform constant $v outside hal/<plat>/:"
    echo "$hits"
    exit 1
  fi
done
echo "PASS: platform constants only in hal/<plat>/"
