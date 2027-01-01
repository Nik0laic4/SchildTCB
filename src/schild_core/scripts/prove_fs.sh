#!/usr/bin/env bash
# Schild TCB FS v1 SPARK formal-verification gate.
# Proves the FS core (prove_fs.gpr: disk model / tree / allocator / root model)
# with GNATprove Level 4 and fails on any unproved verification condition.
#
# This mirrors scripts/verify.sh (which gates the root-task daemons via
# verify.gpr) for the FS track: the FS units are NOT linked into the ELF and are
# proved by their own project, so they need their own gate.  See the audit
# finding "Ф2: доказательства ФС не гейтятся CI".
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "$0")/.." && pwd)"
cd "$ROOT_DIR"

find_gnatprove() {
  if command -v gnatprove >/dev/null 2>&1; then
    command -v gnatprove
  elif [ -n "${GNATPROVE:-}" ] && [ -x "$GNATPROVE" ]; then
    printf '%s\n' "$GNATPROVE"
  else
    ls -1d "$HOME"/.local/share/alire/releases/gnatprove_*/bin/gnatprove 2>/dev/null | head -1
  fi
}

find_gnat_bin() {
  if [ -n "${TOOL:-}" ] && [ -x "$TOOL/gcc" ]; then
    printf '%s\n' "$TOOL"
  else
    ls -1d "$HOME"/.local/share/alire/toolchains/gnat_native_*/bin 2>/dev/null | head -1
  fi
}

GNATPROVE_BIN="$(find_gnatprove)"
if [ -z "$GNATPROVE_BIN" ] || [ ! -x "$GNATPROVE_BIN" ]; then
  echo "ERROR: gnatprove not found (PATH, \$GNATPROVE, or an Alire release)." >&2
  echo "Install it with 'alr install gnatprove' and retry." >&2
  exit 2
fi

GNAT_BIN="$(find_gnat_bin)"
if [ -z "$GNAT_BIN" ]; then
  echo "ERROR: GNAT compiler (gnat_native toolchain) not found." >&2
  exit 2
fi

export PATH="$(dirname "$GNATPROVE_BIN"):$GNAT_BIN:$PATH"

echo "GNATprove: $GNATPROVE_BIN"
echo "GNAT:      $GNAT_BIN/gcc"
echo "Proving prove_fs.gpr (mode=all, level=4) ..."
mkdir -p obj/prove_fs/gnatprove
LOG="obj/prove_fs/gnatprove.stdout"
gnatprove -P prove_fs.gpr --mode=all --level=4 2>&1 | tee "$LOG"
if grep -qE ' (low|medium|high):' "$LOG"; then
  echo "ERROR: FS v1 verification conditions remain UNPROVED." >&2
  grep -nE '^[[:space:]]*(low|medium|high):' "$LOG" >&2 || true
  exit 1
fi
echo "FS v1 SPARK proof passed: all verification conditions proved."
