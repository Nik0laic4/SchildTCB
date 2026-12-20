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

# H68b: the passive-server units are copied into tools/sel4/src/ for the
# runtime build (the runtime overlay cannot see src/02_security/ without the
# schild_root_task.ads name clash).  Keep the copies byte-identical to the
# canonical (SPARK-proved) sources so a re-proof is never stale in the image.
CANON="$(cd "$(dirname "$0")/.." && pwd)/src/02_security"
RUNTIME="$(cd "$(dirname "$0")/.." && pwd)/tools/sel4/src"
for u in schild_passive_dispatcher schild_token_bucket schild_badge_epoch; do
  for ext in ads adb; do
    if ! diff -q "$CANON/$u.$ext" "$RUNTIME/$u.$ext" >/dev/null 2>&1; then
      echo "FAIL: $u.$ext drifted between src/02_security/ and tools/sel4/src/"
      echo "Fix: copy the canonical $u.$ext over tools/sel4/src/$u.$ext"
      exit 1
    fi
  done
done
echo "PASS: runtime copies in sync"

# P5 MR-врезка: the proved MR packer (Schild_IPC_MR) and its C wrapper
# (Schild_IPC_MR_C) live canonically in the arm64 proof crate and are copied
# into tools/sel4/src/ for the x86 runtime build.  Keep the copies
# byte-identical so the x86 image never carries a stale packer.
IPC_CANON="$(cd "$(dirname "$0")/.." && pwd)/arm64/ada"
for u in schild_ipc_mr schild_ipc_mr_c; do
  for ext in ads adb; do
    if ! diff -q "$IPC_CANON/$u.$ext" "$RUNTIME/$u.$ext" >/dev/null 2>&1; then
      echo "FAIL: $u.$ext drifted between arm64/ada/ and tools/sel4/src/"
      echo "Fix: copy the canonical $u.$ext over tools/sel4/src/$u.$ext"
      exit 1
    fi
  done
done
echo "PASS: MR packer copies in sync"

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
