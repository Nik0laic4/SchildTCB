#!/usr/bin/env bash
# Tier-A dependency audit (review #11): list the `with` dependencies of each
# Tier-A unit and flag any whose BODY is SPARK_Mode => Off and that is NOT in
# the Tier-B allowlist (the contracted abstractions Tier A may depend on).
# The tier rule is "Tier A depends on Tier-B specifications, never Tier-B
# bodies"; a Tier-B body may only be trusted through a contracted spec that is
# explicitly listed here (this is the minimal predecessor of tier_manifest.toml).
set -euo pipefail
ROOT_DIR="$(cd "$(dirname "$0")/.." && pwd)"
SRC="$ROOT_DIR/src"

# Tier-A units (the provable root-task core).
ALLOWLIST='schild_sel4_syscall|schild_root_task|schild_boot_manager|schild_audit_logger|schild_mls_policy|schild_cap_space|schild_process_manager|schild_fs_server'

# Tier-B abstractions whose body is Off (trusted seam) but whose spec is
# contracted; Tier A may `with` these.  Keep in sync with the ASSURANCE seam
# registry until tier_manifest.toml (stage 1) replaces this list.
TIER_B_ALLOWLIST='schild_log|schild_sel4_ipc|schild_sel4_syscall|schild_ipc_ports'

files=$(find "$SRC" \( -name '*.ads' -o -name '*.adb' \) \
        | grep -E "/($ALLOWLIST)\.(ads|adb)$" | sort || true)

viol=0
while IFS= read -r f; do
  [ -z "$f" ] && continue
  base="$(basename "$f")"
  deps=$(grep -oE '^[[:space:]]*with[[:space:]]+[A-Za-z0-9_.]+' "$f" \
         | sed -E 's/.*with[[:space:]]+//' | sort -u || true)
  off=""
  for d in $deps; do
    case "$d" in System|Interfaces|Ada.*) continue;; esac
    fname=$(echo "$d" | tr '.' '-' | tr '[:upper:]' '[:lower:]')
    if echo "$fname" | grep -qE "^(${TIER_B_ALLOWLIST})$"; then
      continue
    fi
    body=$(find "$SRC" -name "${fname}.adb" 2>/dev/null | head -1 || true)
    if [ -n "$body" ] && [ "$(grep -cE 'SPARK_Mode[[:space:]]*=>[[:space:]]*Off' "$body" 2>/dev/null || true)" -gt 0 ]; then
      off="$off ${d}"
    fi
  done
  if [ -n "$off" ]; then
    echo "TIER-DEP VIOLATION: $base -> Off bodies:$off"
    viol=$((viol + 1))
  fi
done <<< "$files"
echo "check_tier_deps: $viol violations"
exit "$viol"
