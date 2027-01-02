#!/usr/bin/env bash
# Schild TCB standalone-kernel SPARK Level-4 proof, batched.
#
# Proving modules in chunks is equivalent to a single end-to-end run: SPARK
# proves each unit against its own spec, so the per-module verdict is identical.
# This script chunks the ~180 kernel modules (BATCH per gnatprove invocation)
# and writes a per-module verdict report + aggregate.
#
# Usage:
#   bash scripts/prove_kernel.sh               # full, uncached (CI gate)
#   bash scripts/prove_kernel.sh --incremental # reuse cached chunks (local iteration)
#   bash scripts/prove_kernel.sh --chunk N     # prove chunk N only (CI matrix runner)
#   bash scripts/prove_kernel.sh --aggregate   # combine chunk_N.txt -> report + metrics
#   bash scripts/prove_kernel.sh --nchunks     # print chunk count (CI matrix sizing)
#   BATCH=20 bash scripts/prove_kernel.sh      # 20 modules per chunk (default)
set -u

ROOT_DIR="$(cd "$(dirname "$0")/.." && pwd)"
cd "$ROOT_DIR"

# H99 scaffold exclusions (On spec + Off stub, not in TCB, not linked).  Defined
# once here so both --nchunks (early exit, no gnatprove) and the main flow share it.
SCAFFOLD_MODULES=(schild_user_memory schild_user_reaper schild_net_crypto schild_stack_sanitizer schild_user_thread schild_user_vfs schild_user_quotas schild_user_irq schild_net_config schild_server_init)

# --nchunks: print the chunk count for the CI matrix (no gnatprove needed).
if [ "${1:-}" = "--nchunks" ]; then
  BATCH="${BATCH:-20}"
  mapfile -t MODS < <(find src -name '*.adb' -not -path '*/null/*' -exec basename {} .adb \; | sort)
  FILTERED=()
  for m in "${MODS[@]}"; do
    skip=0
    for s in "${SCAFFOLD_MODULES[@]}"; do [ "$m" = "$s" ] && skip=1; done
    [ "$skip" = "0" ] && FILTERED+=("$m")
  done
  echo $(( (${#FILTERED[@]}+BATCH-1)/BATCH ))
  exit 0
fi

# gnatprove discovery: PATH first (fresh 'alr install' -> ~/.alire/bin), then the
# legacy Alire release path (prove_kernel.sh used to hardcode only the latter).
GP="$(command -v gnatprove 2>/dev/null)"
if [ -z "$GP" ]; then
  GP="$(ls -1d "$HOME"/.local/share/alire/releases/gnatprove_*/bin/gnatprove 2>/dev/null | head -1)"
fi
GNAT="$(ls -1d "$HOME"/.local/share/alire/toolchains/gnat_native_*/bin 2>/dev/null | head -1)"

if [ -z "$GP" ] || [ ! -x "$GP" ]; then
  echo "ERROR: gnatprove not found (PATH or ~/.local/share/alire/releases/gnatprove_*/bin)." >&2
  echo "Install it with 'alr install gnatprove' and retry." >&2
  exit 2
fi
if [ -z "$GNAT" ] || [ ! -x "$GNAT/gcc" ]; then
  echo "ERROR: GNAT compiler (gnat_native toolchain) not found." >&2
  exit 2
fi

export PATH="$(dirname "$GP"):$GNAT:$PATH"

BATCH="${BATCH:-20}"
OUT="${OUT:-obj/proof/report.txt}"
mkdir -p obj/proof

# Mode: full (default) | incremental | chunk N | aggregate
MODE="full"
CHUNK_NO=""
case "${1:-}" in
  --incremental) MODE="incremental";;
  --chunk) MODE="chunk"; CHUNK_NO="${2:-}";;
  --aggregate) MODE="aggregate";;
esac
INCREMENTAL=0
[ "$MODE" = "incremental" ] && INCREMENTAL=1
CACHE_DIR="obj/proof/cache"

# Global fingerprints (any change => every chunk re-proved):
#   SPEC_FP — every .ads (contracts the proof depends on);
#   VER_FP  — gnatprove version + the exact flags + the proof Source_Dirs/switches.
SPEC_FP=$(find src -name '*.ads' -not -path '*/null/*' -print0 2>/dev/null | sort -z | xargs -0 cat 2>/dev/null | sha256sum | cut -d' ' -f1)
VER_FP=$(( gnatprove --version 2>&1 | head -1; echo "L4 mode=all j$(nproc)"; echo "src src/00_root_task src/01_hardware src/02_security src/03_crypto src/04_userland src/05_fs src/common hal/common hal/t580 arm64/ada"; echo "-gnat2022 -gnatwa" ) | sha256sum | cut -d' ' -f1)

# Exclude the null-stub directory (src/04_userland/null/): its ledger stub is a
# build artifact compiled only in the public profile, not a proof source, and it
# is not listed in the proof project's Source_Dirs (gnatprove would fail on it).
mapfile -t MODS < <(find src -name '*.adb' -not -path '*/null/*' -exec basename {} .adb \; | sort)
SWEPT=${#MODS[@]}   # modules swept before scaffold exclusion (canonical metric)

# H99: exclude scaffold modules from proof (On spec + Off stub, not in TCB, not linked).
# (SCAFFOLD_MODULES is defined at the top of this script, shared with --nchunks.)
FILTERED=()
for m in "${MODS[@]}"; do
  skip=0
  for s in "${SCAFFOLD_MODULES[@]}"; do
    if [ "$m" = "$s" ]; then skip=1; break; fi
  done
  [ "$skip" = "0" ] && FILTERED+=("$m")
done
MODS=("${FILTERED[@]}")
TOTAL=${#MODS[@]}
echo "modules: $TOTAL" >&2

# Finalize: summary + canonical metrics + gate + (full mode only) regenerate docs.
finalize() {
  echo "=== SUMMARY ===" >> "$OUT"
  echo "total      : $TOTAL" >> "$OUT"
  echo "proved     : $(grep -c '^PROVED' "$OUT" || true)" >> "$OUT"
  echo "not-proved : $(grep -c '^NOT-PROVED' "$OUT" || true)" >> "$OUT"
  echo "skipped    : $(grep -c '^SKIPPED' "$OUT" || true)" >> "$OUT"
  echo "no-output  : $(grep -c '^NO-OUTPUT' "$OUT" || true)" >> "$OUT"

  PROVED=$(grep -c '^PROVED' "$OUT" || true)
  NOTPROVED=$(grep -c '^NOT-PROVED' "$OUT" || true)
  SKIPPED=$(grep -c '^SKIPPED' "$OUT" || true)
  NOOUTPUT=$(grep -c '^NO-OUTPUT' "$OUT" || true)
  SCAFFOLD=${#SCAFFOLD_MODULES[@]}
  cat > obj/proof/metrics.json <<JSON
{
  "swept": $SWEPT,
  "in_proof": $TOTAL,
  "proved": $PROVED,
  "skipped": $SKIPPED,
  "not_proved": $NOTPROVED,
  "no_output": $NOOUTPUT,
  "scaffold_excluded": $SCAFFOLD
}
JSON

  # Gate: fail hard if any module is NOT-PROVED (Level-4 claim is "not-proved: 0").
  if [ "$NOTPROVED" -ne 0 ]; then
    echo "ERROR: $NOTPROVED module(s) NOT-PROVED (see $OUT)." >&2
    grep '^NOT-PROVED' "$OUT" >&2 || true
    exit 1
  fi

  # Regenerate the canonical numbers into every public artifact (README, textbook,
  # ASSURANCE, ARTICLE) so the published figures never drift from this run.  Skipped
  # in --incremental/--chunk: a local/matrix convenience must not re-pin the SHA.
  # A failure here is a warning, not a proof failure.
  if [ "$MODE" = "full" ] || [ "$MODE" = "aggregate" ]; then
    python3 "$ROOT_DIR/scripts/generate_metrics.py" || {
      echo "WARNING: generate_metrics.py failed — artifacts not refreshed." >&2
    }
  fi
}

# Aggregate mode (CI): combine per-chunk verdict files produced by --chunk N.
if [ "$MODE" = "aggregate" ]; then
  : > "$OUT"
  for f in obj/proof/chunk_*.txt; do
    [ -f "$f" ] && cat "$f" >> "$OUT"
  done
  finalize
  echo "Report: $OUT"
  echo "Metrics: obj/proof/metrics.json"
  exit 0
fi

NCHUNKS=$(( (TOTAL+BATCH-1)/BATCH ))
# Full/incremental append per-chunk verdicts to $OUT, so start from an empty
# report (aggregate mode clears its own copy above; --chunk writes chunk_N.txt).
: > "$OUT"
for ((i=0; i<TOTAL; i+=BATCH)); do
  n=$((i/BATCH+1))
  if [ "$MODE" = "chunk" ] && [ "$n" -ne "$CHUNK_NO" ]; then
    continue
  fi
  chunk=("${MODS[@]:i:BATCH}")

  if [ "$INCREMENTAL" = "1" ]; then
    chunk_fp=$(
      {
        for m in "${chunk[@]}"; do
          find src -name "$m.adb" 2>/dev/null | head -1 | xargs -r cat 2>/dev/null
        done
        echo "$SPEC_FP"; echo "$VER_FP"
      } | sha256sum | cut -d' ' -f1
    )
    cache_file="$CACHE_DIR/$chunk_fp"
    if [ -f "$cache_file" ]; then
      cat "$cache_file" >> "$OUT"
      echo "chunk $n/$NCHUNKS cached" >&2
      continue
    fi
  fi

  mains=""
  for m in "${chunk[@]}"; do mains+=" \"$m.adb\","; done
  mains="${mains%,}"
  cat > /tmp/proof_batch.gpr <<EOF
project Proof_Batch is
   for Source_Dirs use ("$ROOT_DIR/src",
                        "$ROOT_DIR/src/00_root_task",
                        "$ROOT_DIR/src/01_hardware",
                        "$ROOT_DIR/src/02_security",
                        "$ROOT_DIR/src/03_crypto",
                        "$ROOT_DIR/src/04_userland",
                        "$ROOT_DIR/src/05_fs",
                        "$ROOT_DIR/src/common",
                        "$ROOT_DIR/hal/common",
                        "$ROOT_DIR/hal/t580",
                        "$ROOT_DIR/arm64/ada");
   for Object_Dir use "$ROOT_DIR/obj/proof";
   for Main use ($mains);
   package Compiler is
      for Default_Switches ("Ada") use ("-gnat2022", "-gnatwa");
   end Compiler;
end Proof_Batch;
EOF
  rm -rf obj/proof/gnatprove
  if ! gnatprove -P /tmp/proof_batch.gpr --level=4 --mode=all -j$(nproc) > /tmp/proof_batch.log 2>&1; then
    echo "ERROR: gnatprove failed (chunk $n/$NCHUNKS):" >&2
    tail -30 /tmp/proof_batch.log >&2
    exit 1
  fi
  outfile=obj/proof/gnatprove/gnatprove.out
  python3 "$ROOT_DIR/scripts/classify_gnatprove.py" "$outfile" "$ROOT_DIR" "${chunk[@]}" > /tmp/chunk_verdicts.txt

  if [ "$MODE" = "chunk" ]; then
    cat /tmp/chunk_verdicts.txt > "obj/proof/chunk_$n.txt"
    echo "chunk $n/$NCHUNKS -> obj/proof/chunk_$n.txt" >&2
    exit 0
  fi

  cat /tmp/chunk_verdicts.txt >> "$OUT"
  if [ "$INCREMENTAL" = "1" ]; then
    mkdir -p "$CACHE_DIR"
    cp /tmp/chunk_verdicts.txt "$cache_file"
  fi
  echo "chunk $n/$NCHUNKS done" >&2
done

finalize
echo "Report: $OUT"
echo "Metrics: obj/proof/metrics.json"
