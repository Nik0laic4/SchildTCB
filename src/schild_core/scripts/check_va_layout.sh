#!/usr/bin/env bash
# =============================================================================
# Schild TCB -- root-task VA layout check (auditor review #1).
#
# The device MMIO VAs (HPET / LAPIC / BootInfo) are derived from the linker
# `_end` symbol (rt_linker.ld + schild_platform_config.ads), so they can never
# collide with the growing root-task image/.bss (H87 class).  This gate asserts
# the image/.bss still ends below the fixed frames:
#     _end < 0x500000   (kernel IPC-buffer / first fixed-frame bound)
#     _end < 0x520000   (first shared frame)
#
# Usage: ./check_va_layout.sh
# =============================================================================
set -euo pipefail

ELF="$(cd "$(dirname "$0")/.." && pwd)/tools/sel4/root_task.elf"
[ -f "$ELF" ] || { echo "ERROR: $ELF not found (run build.sh first)"; exit 1; }

END_HEX="$(nm "$ELF" 2>/dev/null | awk '$3 == "_end" { print $1; exit }')"
if [ -z "$END_HEX" ]; then
  END_HEX="$(readelf -sW "$ELF" 2>/dev/null | awk '$8 == "_end" { print $2; exit }')"
fi
[ -n "$END_HEX" ] || { echo "ERROR: _end symbol not found in $ELF"; exit 1; }
END_HEX="$(printf '%s' "$END_HEX" | sed 's/^0*//')"
[ -n "$END_HEX" ] || END_HEX=0

END_VAL=$((16#$END_HEX))

fail=0
if [ "$END_VAL" -ge $((16#500000)) ]; then
  echo "FAIL: _end (0x$END_HEX) >= 0x500000 (kernel IPC-buffer / first fixed-frame bound)"
  fail=1
fi
if [ "$END_VAL" -ge $((16#520000)) ]; then
  echo "FAIL: _end (0x$END_HEX) >= 0x520000 (first shared frame)"
  fail=1
fi
if [ "$fail" -ne 0 ]; then
  echo "ERROR: root-task image/.bss overlaps the fixed frames (see above)."
  exit 1
fi

BASE=$(( (END_VAL + 16#FFF) & ~16#FFF ))
printf 'PASS: _end = 0x%X < 0x500000 (fixed frames safe)\n' "$END_VAL"
printf '      Device_VA_Base = 0x%X\n' "$BASE"
printf '      Hpet_VA        = 0x%X\n' "$BASE"
printf '      Lapic_VA       = 0x%X\n' "$((BASE + 16#1000))"
printf '      BootInfo_VA    = 0x%X\n' "$((BASE + 16#2000))"
printf '      BootInfo2_VA   = 0x%X\n' "$((BASE + 16#3000))"
