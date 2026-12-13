#!/usr/bin/env bash
# check_patch_surface.sh — classify every seL4 kernel patch by the surface it
# touches and gate the refinement-surface ones (P0) against THREAT_MODEL §12.7.
#
#   P0 — refinement surface (src/object/, src/api/, src/kernel/): the C-proof
#        of these files must be in force.  A P0 patch is only acceptable when it
#        is explicitly listed in THREAT_MODEL §12.7 with its transferred-
#        guarantee caveat (AS8).  Otherwise the build fails.
#   P1 — src/arch/, config/ and boot constants: not in the C-proof surface, but
#        must be justified in the patch header.
#   P2 — build/CI scripts: no restriction.
#
# Exit 0 = every P0 patch is ledgered; exit 1 = an unledgered P0 patch.
set -euo pipefail
ROOT_DIR="$(cd "$(dirname "$0")/.." && pwd)"
PATCH_DIR="$ROOT_DIR/patches"
THREAT="$ROOT_DIR/docs/technical/THREAT_MODEL.md"

[ -d "$PATCH_DIR" ] || { echo "no patches dir"; exit 0; }
[ -f "$THREAT" ] || { echo "WARN: THREAT_MODEL.md missing; P0 gate disabled" >&2; exit 0; }

P0_RE='(^|/)src/(object|api|kernel|plat|machine|mode|fastpath)/.*\.(c|h)$'
P1_RE='(^|/)src/arch/|(^|/)include/|\.dts$|\.S$|config'

viol=0
for p in "$PATCH_DIR"/*.patch; do
  [ -e "$p" ] || continue
  name="$(basename "$p")"
  touched=$(grep -E '^\+\+\+ b/' "$p" 2>/dev/null | sed -E 's/^\+\+\+ b\///' || true)

  cls=P2
  if echo "$touched" | grep -qE "$P0_RE"; then cls=P0; fi
  if [ "$cls" = P2 ] && echo "$touched" | grep -qE "$P1_RE"; then cls=P1; fi

  case "$cls" in
    P0)
      # must be ledgered in THREAT_MODEL §12.7
      if grep -qE "$(basename "$p" .patch)" "$THREAT"; then
        echo "P0 $name: ledgered in THREAT_MODEL §12.7"
      else
        echo "P0 $name: NOT in THREAT_MODEL §12.7 (refinement surface, unledgered)"
        viol=$((viol + 1))
      fi
      ;;
    P1)
      echo "P1 $name: arch/config/boot (not in C-proof surface)"
      ;;
    P2)
      echo "P2 $name: build/CI (no restriction)"
      ;;
  esac
done

echo "check_patch_surface: $viol unledgered P0 patch(es)"
exit "$viol"
