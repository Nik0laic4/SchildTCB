#!/usr/bin/env bash
# =============================================================================
# Schild TCB -- UART console smoke (witness for Schild_Console, HAL).
#
#   run_uart_smoke.sh            # x86 16550 COM1: standalone QEMU boot asserts
#                                #   the console markers (run_tests.sh)
#   run_uart_smoke.sh --pl011    # AArch64 PL011: arm64/ada/build_bare.sh builds
#                                #   hello_world and boots it under qemu-aarch64
#
# This is the witness registered in tier_manifest.toml for Schild_Console
# (off_ledgered).  Success = the platform console banner is observed on the
# emulated UART.
# =============================================================================
set -euo pipefail
cd "$(dirname "$0")/.."

if [ "${1:-}" = "--pl011" ]; then
    exec arm64/ada/build_bare.sh
fi

exec env -u PYTHONHOME -u PYTHONPATH SCHILD_PROFILE=public bash scripts/run_tests.sh
