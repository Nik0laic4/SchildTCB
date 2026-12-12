#!/usr/bin/env bash
# =============================================================================
# ML-KEM-768 known-answer test (KAT), pure Ada (no Python dependency).
#
# Host-side gate: compiles Schild_Mlkem_Kem against the native GNAT toolchain
# and runs the NIST KAT vectors 0/1 (PQCkemKAT_2400.rsp, d/z/m expanded offline)
# plus a KeyGen->Encaps->Decaps round-trip.  Exits non-zero on any mismatch.
#
# The full 100-vector NIST KAT (with the AES-256 CTR_DRBG) is in
# tests/mlkem_kat/ (kat_check.py + PQCkemKAT_2400.rsp).
#
# Tool discovery order:
#   1. gnatmake on PATH
#   2. $TOOL (directory containing the GNAT binaries)
#   3. Alire gnat_native toolchain (~/.local/share/alire/toolchains/...)
# =============================================================================
set -euo pipefail

HERE="$(cd "$(dirname "$0")" && pwd)"   # .../tools/sel4/tests
SEL4_DIR="$(cd "$HERE/.." && pwd)"      # .../tools/sel4

find_gnat_bin() {
  if command -v gnatmake >/dev/null 2>&1; then
    dirname "$(command -v gnatmake)"
  elif [ -n "${TOOL:-}" ] && [ -x "$TOOL/gnatmake" ]; then
    printf '%s\n' "$TOOL"
  else
    ls -1d "$HOME"/.local/share/alire/toolchains/gnat_native_*/bin 2>/dev/null | head -1
  fi
}

GNAT_BIN="$(find_gnat_bin)"
if [ -z "$GNAT_BIN" ]; then
  echo "ERROR: GNAT compiler (gnat_native toolchain) not found." >&2
  exit 2
fi

OBJ="$SEL4_DIR/obj/kat"
rm -rf "$OBJ" && mkdir -p "$OBJ"

echo "GNAT: $GNAT_BIN"
(
  cd "$OBJ"
  "$GNAT_BIN/gnatmake" -gnat2022 -gnatwa -g -O0 \
      -I../../../../src/03_crypto \
      -o mlkem_kat ../../tests/mlkem_kat.adb
)

"$OBJ/mlkem_kat"
