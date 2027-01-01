#!/usr/bin/env bash
# Schild TCB — FS power-cut witness (D2: flush = durable).
#
# Boot 1 writes a marker block + NVMe Flush, then we SIGKILL QEMU (power cut);
# Boot 2 verifies the marker survived — D2: the Flush made it durable.
#
# Uses the bare-metal ISO (schild_os.iso, built with SCHILD_SELFTEST=1).  The
# D1-lost / D3 axioms are NOT witnessed here (SPEC §5.1): QEMU `kill` does not
# drop the host page cache, and on the T580 the internal NVMe never loses power
# (two batteries — main + built-in — keep the volatile write cache alive), so
# the unflushed marker reads SURVIVED in both cases.  A batteryless medium (or
# a separately-powered NVMe) is required to see LOST and witness D1-lost/D3.

set -euo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
cd "$ROOT"

ISO="schild_os.iso"
IMG="/tmp/fs_pwr.img"
QEMU="qemu-system-x86_64"
TIMEOUT="${QEMU_TIMEOUT:-40}"

[ -f "$ISO" ] || { echo "ERROR: $ISO not found (build with SCHILD_SELFTEST=1 ./build.sh)"; exit 1; }

rm -f "$IMG"
qemu-img create -f raw "$IMG" 2M >/dev/null

# --- boot 1: write marker + Flush, then power cut ---
LOG1="/tmp/fs_pwr_boot1.log"
rm -f "$LOG1"
"$QEMU" -boot d -cdrom "$ISO" -m 512M -cpu max \
   -drive file="$IMG",if=none,id=nvme0,format=raw,cache=writeback \
   -device nvme,serial=SCHILD0001,drive=nvme0 \
   -display none -serial "file:$LOG1" 2>/dev/null &
QPID=$!
FOUND=0
for i in $(seq 1 "$((TIMEOUT * 4))"); do
   if grep -q "\[PWR\] wrote+flushed" "$LOG1" 2>/dev/null; then FOUND=1; break; fi
   sleep 0.25
done
kill -9 "$QPID" 2>/dev/null || true
wait "$QPID" 2>/dev/null || true
if [ "$FOUND" -ne 1 ]; then
   echo "FAIL: boot 1 never printed '[PWR] wrote+flushed'"
   grep -E "\[PWR\]|\[NVFS\]|\[NVME\]" "$LOG1" | tail -6 || true
   exit 1
fi
echo "PASS: boot 1 wrote+flushed; power cut applied"

# --- boot 2: read back + verify DURABLE ---
LOG2="/tmp/fs_pwr_boot2.log"
rm -f "$LOG2"
timeout "$TIMEOUT" "$QEMU" -boot d -cdrom "$ISO" -m 512M -cpu max \
   -drive file="$IMG",if=none,id=nvme0,format=raw,cache=writeback \
   -device nvme,serial=SCHILD0001,drive=nvme0 \
   -display none -serial "file:$LOG2" 2>/dev/null || true
grep -E "\[PWR\]" "$LOG2" | tail -3 || true
if grep -q "\[PWR\] readback: DURABLE" "$LOG2"; then
   echo "PASS: D2 (flush = durable) — marker survived the power cut"
else
   echo "FAIL: D2 (flush = durable) — marker did not survive"
   exit 1
fi

# D4 (torn detected by checksum) is a single-boot check — the torn-marker test
# runs on every boot, so it is already in the boot-2 log.
if grep -q "\[PWR\] torn: DETECTED" "$LOG2"; then
   echo "PASS: D4 (torn write detected by checksum)"
else
   echo "FAIL: D4 (torn detected) — checksum did not flag the torn write"
   exit 1
fi

# D1-lost (unflushed) marker — informational, not a PASS/FAIL.  SURVIVED here is
# a constant (QEMU host cache; T580 battery), not a property of the FS.  On a
# batteryless medium the same line must read LOST, which is the D1-lost witness.
grep -E "\[PWR\] unflushed:" "$LOG2" | tail -1 || echo "[PWR] unflushed: (no marker)"
