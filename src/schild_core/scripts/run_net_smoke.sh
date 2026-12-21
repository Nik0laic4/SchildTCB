#!/usr/bin/env bash
set -euo pipefail

# Schild TCB — QEMU network smoke test (CI regression marker).
#
# Boots the built ISO with an e1000 NIC on QEMU user-mode NAT, then drives a
# full network cycle from the host through a TCP hostfwd: ARP -> TCP handshake
# -> HTTP GET -> 200.  The in-guest markers assert the ARP/TCP/HTTP path; the
# HTTP=200 asserts the end-to-end round-trip.  (ICMP cannot be forwarded by
# QEMU user NAT, so the ICMP path is covered by the TCP/IP layer here; the
# hardware smoke on T580 exercises ICMP directly.)
#
# Usage:
#   bash scripts/run_net_smoke.sh
#   SKIP_BUILD=1 bash scripts/run_net_smoke.sh   # reuse the existing ISO
#
# Env:
#   SCHILD_IP    guest IPv4 for the QEMU user NAT (default 10.0.2.15)
#   HOST_PORT    host TCP port forwarded to guest:80 (default 8080)
#   QEMU_TIMEOUT boot timeout in seconds (default 45)

ROOT_DIR="$(cd "$(dirname "$0")/.." && pwd)"
ISO="$ROOT_DIR/sel4_primary.iso"
SERIAL_LOG="$(mktemp -t schild_net_smoke.XXXXXX)"
SCHILD_IP="${SCHILD_IP:-10.0.2.15}"
HOST_PORT="${HOST_PORT:-8080}"
QEMU_TIMEOUT="${QEMU_TIMEOUT:-45}"

cleanup() {
  kill "${QPID:-}" 2>/dev/null || true
  wait "${QPID:-}" 2>/dev/null || true
  rm -f "$SERIAL_LOG"
}
trap cleanup EXIT

echo "[net-smoke] build (SCHILD_IP=$SCHILD_IP) ..."
if [ "${SKIP_BUILD:-0}" != "1" ]; then
  (cd "$ROOT_DIR" && env -u PYTHONHOME -u PYTHONPATH \
     SCHILD_IP="$SCHILD_IP" SEL4_PRIMARY=1 bash build.sh >/dev/null)
fi

echo "[net-smoke] boot QEMU (e1000 + hostfwd :$HOST_PORT -> guest:80) ..."
qemu-system-x86_64 -boot d -cdrom "$ISO" -m 512M -cpu max \
  -device e1000,netdev=n0 \
  -netdev user,id=n0,hostfwd=tcp::"$HOST_PORT"-:80 \
  -display none -serial "file:$SERIAL_LOG" &
QPID=$!

for _ in $(seq 1 "$QEMU_TIMEOUT"); do
  grep -qF "==== Root Task ready ====" "$SERIAL_LOG" 2>/dev/null && break
  sleep 1
done

echo "[net-smoke] HTTP GET via hostfwd :$HOST_PORT ..."
HTTP="$(curl -s -o /dev/null -w '%{http_code}' --max-time 10 \
  "http://127.0.0.1:$HOST_PORT/" 2>/dev/null || echo "000")"

echo "[net-smoke] HTTP code = $HTTP"

FAIL=0
for m in "[NET] RX ARP" "[NET] TX ARP" "[NET] TX TCP" "[HTTP] reply sent" "[TCP] FIN sent"; do
  if grep -qF "$m" "$SERIAL_LOG"; then
    echo "PASS: $m"
  else
    echo "FAIL: $m"
    FAIL=1
  fi
done

if [ "$HTTP" != "200" ]; then
  echo "FAIL: expected HTTP=200, got $HTTP"
  FAIL=1
fi

if [ "$FAIL" != "0" ]; then
  echo "[net-smoke] --- serial tail ---"
  tail -40 "$SERIAL_LOG" || true
fi

exit "$FAIL"
