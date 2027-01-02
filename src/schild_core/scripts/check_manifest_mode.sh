#!/usr/bin/env bash
# Manifest↔code consistency gate (Ф4): tier_manifest `body` must match the actual
# SPARK_Mode of the unit's .adb body.
#   body = "on_proved"   -> the .adb package body must NOT be SPARK_Mode => Off;
#   body = "off_ledgered"-> the .adb package body must BE SPARK_Mode => Off.
# Units with no Ada body (C/ASM shims) are skipped (handled by gen_seams.py).
set -euo pipefail
ROOT_DIR="$(cd "$(dirname "$0")/.." && pwd)"
MANIFEST="$ROOT_DIR/src/tier_manifest.toml"

[ -f "$MANIFEST" ] || { echo "ERROR: missing $MANIFEST" >&2; exit 2; }

python3 - "$MANIFEST" "$ROOT_DIR" <<'PYEOF'
import sys, os, re, tomllib
manifest, root = sys.argv[1], sys.argv[2]
m = tomllib.load(open(manifest, 'rb'))

SRC_ROOTS = ('src', 'tools/sel4/src', 'hal', 'arm64')

def find_adb(unit):
    stem = unit.lower()
    for base in SRC_ROOTS:
        base_path = os.path.join(root, base)
        if not os.path.isdir(base_path):
            continue
        for dirpath, _, files in os.walk(base_path):
            for f in files:
                if f.lower() == stem + '.adb':
                    return os.path.join(dirpath, f)
    return None

def package_body_mode(adb_path):
    with open(adb_path, encoding='utf-8', errors='replace') as f:
        txt = f.read()
    # "package body X with SPARK_Mode => On|Off is"
    m = re.search(r'package\s+body\s+\w+\s+with\s+SPARK_Mode\s*=>\s*(On|Off)', txt, re.I)
    if m:
        return m.group(1).lower()
    # package body without SPARK_Mode in the with-clause: a body-level pragma
    # "SPARK_Mode => Off" or "SPARK_Mode (Off)" makes it Off; otherwise inherits.
    if re.search(r'\bSPARK_Mode\s*=>\s*Off\b', txt, re.I) \
       or re.search(r'\bSPARK_Mode\s*\(\s*Off\s*\)', txt, re.I):
        return 'off'
    return 'on'

viol = 0
for tier in ('tier_a', 'tier_b'):
    u = m.get(tier, {}).get('units', {})
    if not isinstance(u, dict):
        continue
    for name, body in u.items():
        if not isinstance(body, dict):
            continue
        mode = body.get('body')
        if mode not in ('on_proved', 'off_ledgered'):
            continue
        adb = find_adb(name)
        if adb is None:
            continue  # C/ASM shim (no Ada body)
        actual = package_body_mode(adb)
        expected = 'on' if mode == 'on_proved' else 'off'
        if actual != expected:
            print(f"MANIFEST-MODE VIOLATION: {name} manifest body={mode} but .adb is "
                  f"SPARK_Mode {'On' if actual == 'on' else 'Off'} ({adb})")
            viol += 1

print(f"check_manifest_mode: {viol} violations")
sys.exit(1 if viol else 0)
PYEOF
