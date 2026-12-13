#!/usr/bin/env bash
# Tier-A/B dependency gate (v2, manifest-driven).
#
# Reads src/tier_manifest.toml and enforces over the source tree (src/ + tools/):
#   1. every `with` of a provable Tier-A unit is in (Tier A ∪ Tier B ∪ System/Interfaces/Ada.*);
#   2. no Tier-B unit `with`es a provable Tier-A unit (acyclicity).
#
# Tier-A seams (schild_fs_server, schild_sel4_syscall) are SPARK_Mode => Off and
# are not part of the proof, so their platform dependencies are not gated here.
#
# Exit status is the violation count (non-zero blocks the CI).
set -euo pipefail
ROOT_DIR="$(cd "$(dirname "$0")/.." && pwd)"
MANIFEST="$ROOT_DIR/src/tier_manifest.toml"

[ -f "$MANIFEST" ] || { echo "ERROR: missing $MANIFEST" >&2; exit 2; }

read_manifest() {
  python3 - "$MANIFEST" <<'PYEOF'
import sys, tomllib
m = tomllib.load(open(sys.argv[1], 'rb'))
a  = [u.lower() for u in m.get('tier_a', {}).get('units', [])]
b  = [u.lower() for u in m.get('tier_b', {}).get('units', {}).keys()]
print("A='" + ' '.join(a) + "'")
print("B='" + ' '.join(b) + "'")
PYEOF
}

eval "$(read_manifest)"

# lower-case, dots -> dashes, so "Schild_Sel4_Ipc" matches the file stem
# "schild_sel4_ipc" (Ada.Text_IO is handled by the System/Ada case).
stem_of() {
  printf '%s' "$1" | tr '.' '-' | tr '[:upper:]' '[:lower:]'
}

in_set() {
  local needle="$1"; shift
  local hay
  for hay in "$@"; do [ "$hay" = "$needle" ] && return 0; done
  return 1
}

with_deps() {
  local f="$1"
  grep -oE '^[[:space:]]*with[[:space:]]+[A-Za-z0-9_.]+[[:space:]]*;' "$f" \
    | sed -E 's/.*with[[:space:]]+//; s/[[:space:]]*;[[:space:]]*$//' | sort -u || true
}

viol=0

# --- Forward: provable Tier-A deps ⊆ Tier A ∪ Tier B ∪ {System, Interfaces, Ada.*} ---
for u in $A; do
  while IFS= read -r f; do
    [ -z "$f" ] && continue
    base="$(basename "$f")"
    for d in $(with_deps "$f"); do
      case "$d" in System|Interfaces|Ada.*) continue;; esac
      s="$(stem_of "$d")"
      if in_set "$s" $A $B; then continue; fi
      echo "TIER-DEP VIOLATION: $base -> $d (not in tier A/B manifest)"
      viol=$((viol + 1))
    done
  done < <(find "$ROOT_DIR/src" "$ROOT_DIR/tools" \( -name "${u}.ads" -o -name "${u}.adb" \) 2>/dev/null)
done

# --- Backward (acyclicity): Tier B must not `with` provable Tier A ---
for u in $B; do
  while IFS= read -r f; do
    [ -z "$f" ] && continue
    base="$(basename "$f")"
    for d in $(with_deps "$f"); do
      case "$d" in System|Interfaces|Ada.*) continue;; esac
      ds="$(stem_of "$d")"
      if in_set "$ds" $A; then
        echo "TIER-DEP VIOLATION (cycle): $base (Tier B) -> Tier A $d"
        viol=$((viol + 1))
      fi
    done
  done < <(find "$ROOT_DIR/src" "$ROOT_DIR/tools" \( -name "${u}.ads" -o -name "${u}.adb" \) 2>/dev/null)
done

echo "check_tier_deps: $viol violations"
exit "$viol"
