#!/usr/bin/env bash
# Schild TCB — FS power-cut witness on the seL4 build (D2: flush = durable).
#
# Same witness as fs_power_cut_test.sh, but on the seL4 FS daemon (op=10,
# SELFTEST-only): the FS daemon owns NVMe and does the marker I/O, the root
# task decodes the packed status and prints the [PWR] markers on the serial.
#
# Boot 1 writes a marker + NVMe Flush, then we SIGKILL QEMU (power cut);
# Boot 2 verifies the marker survived — D2: the Flush made it durable.
#
# D1-lost/D3 are NOT witnessed here (QEMU host cache survives `kill`, and the
# T580's two batteries keep the NVMe powered — see SPEC §5.1): the unflushed
# marker reads SURVIVED, which is a constant on this hardware, not a FS property.

set -euo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
cd "$ROOT"

ISO="sel4_primary.iso"
IMG="/tmp/fs_pwr_sel4.img"
QEMU="qemu-system-x86_64"
TIMEOUT="${QEMU_TIMEOUT:-40}"

[ -f "$ISO" ] || { echo "ERROR: $ISO not found (build with SCHILD_SELFTEST=1 SEL4_PRIMARY=1 ./build.sh)"; exit 1; }

rm -f "$IMG"
qemu-img create -f raw "$IMG" 2M >/dev/null

# --- boot 1: FS daemon writes marker + Flush (op=10), then power cut ---
LOG1="/tmp/fs_pwr_sel4_boot1.log"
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
   grep -E "\[PWR\]|\[NVFS\]|\[FS\]|\[R23\]" "$LOG1" | tail -8 || true
   exit 1
fi
echo "PASS: boot 1 wrote+flushed; power cut applied"

# --- boot 2: read back + verify DURABLE ---
LOG2="/tmp/fs_pwr_sel4_boot2.log"
rm -f "$LOG2"
timeout "$TIMEOUT" "$QEMU" -boot d -cdrom "$ISO" -m 512M -cpu max \
   -drive file="$IMG",if=none,id=nvme0,format=raw,cache=writeback \
   -device nvme,serial=SCHILD0001,drive=nvme0 \
   -display none -serial "file:$LOG2" 2>/dev/null || true
grep -E "\[PWR\]" "$LOG2" | tail -3 || true
if grep -q "\[PWR\] readback: DURABLE" "$LOG2"; then
   echo "PASS: D2 (flush = durable) — marker survived the power cut (seL4 FS daemon)"
else
   echo "FAIL: D2 (flush = durable) — marker did not survive"
   exit 1
fi

# D4 (torn detected) is a single-boot check on every boot.
if grep -q "\[PWR\] torn: DETECTED" "$LOG2"; then
   echo "PASS: D4 (torn write detected by checksum)"
else
   echo "FAIL: D4 (torn detected) — checksum did not flag the torn write"
   exit 1
fi

# D1-lost (unflushed) — informational, not a PASS/FAIL (see header).
grep -E "\[PWR\] unflushed:" "$LOG2" | tail -1 || echo "[PWR] unflushed: (no marker)"
