#!/usr/bin/env bash
# =============================================================================
# Schild TCB — reproducible gnatcov coverage runner (auditor-grade).
#
# Runs the full source-instrumentation coverage loop for ONE crypto module and
# its host KAT, end-to-end, with a deterministic (non-manual) recipe:
#
#   1. generate a project (Source_Files = the module + the KAT)
#   2. gnatcov instrument  (base64-stdout + manual trigger)
#   3. inject the explicit Dump_Buffers call before `end <main>`
#   4. gprbuild (--src-subdirs + --implicit-with=gnatcov_rts.gpr)
#   5. run -> capture base64 stdout -> extract-base64-trace -> coverage
#
# Usage:
#   bash scripts/run_coverage.sh <kat> <main_proc> <module_spec> <module_body> [more...]
#   e.g. bash scripts/run_coverage.sh aes_kat Aes_KAT schild_aes_soft_core.ads schild_aes_soft_core.adb
#
# Caveats (documented for auditors):
#   * "base64-stdout" + "manual" is used because "bin-file" needs the full
#     runtime (gnatcov_rts_full) and "atexit"/"main-end" are skipped by the GNAT
#     runtime's exit_group. The explicit Dump_Buffers injection is the gnatcov
#     "manual" contract (the caller schedules the dump).
#   * Coverage is per-module statement coverage, not a weighted aggregate.
# =============================================================================
set -euo pipefail

if [ "$#" -lt 3 ]; then
  echo "usage: $0 <kat> <main_proc> <module_spec> <module_body> [more...]" >&2
  exit 2
fi

KAT="$1"; MAIN_PROC="$2"; shift 2
MODS=("$@")                                   # module .ads/.adb files (bodies)
IFS=':' read -ra _sdirs <<< "${SRC_DIR:-src/03_crypto}"
SRC_DIRS=("${_sdirs[@]}" "tools/sel4/tests")

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
cd "$ROOT"

export PATH="$HOME/.alire/bin:$PATH"
GNAT_BIN="$(ls -1d "$HOME"/.local/share/alire/toolchains/gnat_native_*/bin 2>/dev/null | tail -1)"
export PATH="$GNAT_BIN:$PATH"
GPR_BIN="$(ls -1d "$HOME"/.local/share/alire/toolchains/gprbuild_*/bin 2>/dev/null | tail -1)"
export PATH="$GPR_BIN:$PATH"
export GPR_PROJECT_PATH="$HOME/.alire/share/gnatcoverage/gnatcov_rts:$HOME/.alire/share/gpr"

PROJ="${KAT}_Cov"
OBJ="obj/${KAT}_cov"

# 1. project
FILES="$(printf '"%s", ' "${MODS[@]}")\"${KAT}.adb\""
{
  echo "project ${PROJ} is"
  printf '   for Source_Dirs use (%s);\n' "$(printf '"%s", ' "${SRC_DIRS[@]}" | sed 's/, $//')"
  echo "   for Source_Files use (${FILES});"
  echo "   for Object_Dir use \"${OBJ}\";"
  echo "   for Main use (\"${KAT}.adb\");"
  echo '   package Compiler is'
  echo '      for Default_Switches ("Ada") use ("-gnat2022", "-gnatwa", "-g", "-O0");'
  echo '   end Compiler;'
  echo "end ${PROJ};"
} > "${PROJ}.gpr"

# 2. instrument
rm -rf "$OBJ"
gnatcov instrument -P "${PROJ}.gpr" --level=stmt \
  --dump-channel=base64-stdout --dump-trigger=manual

# 3. inject the explicit dump (the gnatcov "manual" contract)
INSTR_DIR="$(ls -d "$OBJ"/*-gnatcov-instr)"
DB_PKG="$(grep -h 'package GCVRT' "$INSTR_DIR"/gcvrt-db*.ads | sed 's/package //; s/ is//')"
sed -i "s/end ${MAIN_PROC};/${DB_PKG}.Dump_Buffers (\"${KAT}\"); end ${MAIN_PROC};/" \
  "$INSTR_DIR/${KAT}.adb"

# 4. build + run + extract + coverage
SUBDIR="$(basename "$INSTR_DIR")"
gprbuild -f -P "${PROJ}.gpr" \
  --src-subdirs="$SUBDIR" --implicit-with=gnatcov_rts.gpr
( cd "$OBJ" && "./${KAT}" > "/tmp/${KAT}.txt" 2>/dev/null )
gnatcov extract-base64-trace "/tmp/${KAT}.txt" "/tmp/${KAT}.srctrace"
gnatcov coverage -P "${PROJ}.gpr" --level=stmt -cstmt "/tmp/${KAT}.srctrace" \
  --annotate=xcov --output-dir="/tmp/${KAT}_out"

# 5. report (per-file statement coverage)
for f in "/tmp/${KAT}_out"/*.adb.xcov; do
  [ -f "$f" ] || continue
  printf '%-40s %s\n' "$(basename "$f")" "$(grep -oE '[0-9]+% statement coverage' "$f" | head -1)"
done
