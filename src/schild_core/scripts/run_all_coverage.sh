#!/usr/bin/env bash
# =============================================================================
# Schild TCB — run gnatcov statement coverage for every host KAT and print a
# per-module summary.  Used by the coverage CI job and locally.
#
# Each entry: <kat> <main_proc> <src_dir> <module...>.  The runner instruments
# the module + the KAT, drives the KAT, and reports stmt coverage.
# =============================================================================
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
cd "$ROOT"

export PATH="$HOME/.alire/bin:$PATH"
GNAT_BIN="$(ls -1d "$HOME"/.local/share/alire/toolchains/gnat_native_*/bin 2>/dev/null | tail -1 || true)"
[ -n "$GNAT_BIN" ] && export PATH="$GNAT_BIN:$PATH"
GPR_BIN="$(ls -1d "$HOME"/.local/share/alire/toolchains/gprbuild_*/bin 2>/dev/null | tail -1 || true)"
[ -n "$GPR_BIN" ] && export PATH="$GPR_BIN:$PATH"
export GPR_PROJECT_PATH="$HOME/.alire/share/gnatcoverage/gnatcov_rts:$HOME/.alire/share/gpr"

SUMMARY="$(mktemp "${TMPDIR:-/tmp}/schild_coverage.XXXXXX")"
trap 'rm -f "$SUMMARY"' EXIT

run_one () {
  local kat="$1" main="$2" srcdir="$3"; shift 3
  SRC_DIR="$srcdir" bash scripts/run_coverage.sh "$kat" "$main" "$@" \
    | grep -E '\.adb\.xcov' \
    | while read -r file pct rest; do
        # <file>.adb.xcov <pct%> statement coverage
        file="${file%.adb.xcov}"
        [ "$file" = "$kat" ] && continue   # drop the KAT's own body
        printf '%-28s %s\n' "$file" "$pct"
      done
}

# ---- table: kat, main, src_dir, modules -------------------------------------
{
  run_one fs_core_kat  Fs_Core_KAT      src/04_userland:src/03_crypto schild_fs_core.ads schild_fs_core.adb schild_hmac_sha256.ads schild_hmac_sha256.adb schild_sha256_compress.ads schild_sha256_compress.adb
  run_one hmac_kat     Hmac_KAT         src/03_crypto   schild_hmac_sha256.ads schild_hmac_sha256.adb schild_sha256_compress.ads schild_sha256_compress.adb
  run_one aes_kat      Aes_KAT          src/03_crypto   schild_aes_soft_core.ads schild_aes_soft_core.adb
  run_one mlkem_kat    Mlkem_KAT        src/03_crypto   schild_mlkem_kem.ads schild_mlkem_kem.adb schild_mlkem_indcpa.ads schild_mlkem_indcpa.adb schild_mlkem_sym.ads schild_mlkem_sym.adb schild_mlkem_cbd.ads schild_mlkem_cbd.adb schild_mlkem_ntt.ads schild_mlkem_ntt.adb schild_mlkem_ntt_reduce.ads schild_mlkem_ntt_reduce.adb schild_mlkem_poly.ads schild_mlkem_poly.adb schild_mlkem_msg.ads schild_mlkem_msg.adb schild_mlkem_compress.ads schild_mlkem_compress.adb schild_mlkem_pvc.ads schild_mlkem_pvc.adb schild_mlkem_pv.ads schild_mlkem_pv.adb schild_mlkem_ser.ads schild_mlkem_ser.adb schild_mlkem_noise.ads schild_mlkem_noise.adb schild_shake.ads schild_shake.adb schild_keccak_1600.ads schild_keccak_1600.adb
  run_one shake_kat    Shake_Kat        src/03_crypto   schild_shake.ads schild_shake.adb schild_keccak_1600.ads schild_keccak_1600.adb
  run_one mldsa_kat    Mldsa_KAT        src/03_crypto   schild_mldsa_sign.ads schild_mldsa_sign.adb schild_mldsa_mont.ads schild_mldsa_mont.adb schild_mldsa_ntt.ads schild_mldsa_ntt.adb schild_mldsa_pack.ads schild_mldsa_pack.adb schild_mldsa_poly.ads schild_mldsa_poly.adb schild_mldsa_polyvec.ads schild_mldsa_polyvec.adb schild_mldsa_reduce.ads schild_mldsa_reduce.adb schild_mldsa_rounding.ads schild_mldsa_rounding.adb schild_mldsa_sample.ads schild_mldsa_sample.adb schild_shake.ads schild_shake.adb schild_keccak_1600.ads schild_keccak_1600.adb
  run_one elf_kat      Elf_KAT          src/04_userland schild_elf_core.ads schild_elf_core.adb
  run_one mtf_kat      Mtf_KAT          src/01_hardware schild_mtf.ads schild_mtf.adb schild_timer.ads schild_timer.adb
  run_one two_level_kat Two_Level_KAT   src/01_hardware schild_scheduler.ads schild_scheduler.adb schild_mtf.ads schild_mtf.adb schild_timer.ads schild_timer.adb
  run_one ipc_kat      Ipc_KAT          src/02_security schild_ipc_ports.ads schild_ipc_ports.adb
  run_one acpi_kat     Acpi_KAT         src/01_hardware schild_acpi_tables.ads schild_acpi_tables.adb
} | awk '{
  m=$1; p=$2; sub(/%/,"",p);
  if (!(m in best) || p+0 > best[m]) best[m]=p+0;
} END {
  for (m in best) printf "%s %d\n", m, best[m];
}' | sort > "$SUMMARY"

# human-readable summary for the log
awk '{ printf "%-28s %d%%\n", $1, $2 }' "$SUMMARY"

echo "== end coverage summary =="

# ---- coverage gate -----------------------------------------------------------
# Per-module floor: a module absent from the baseline must hold 100%; the honest
# residuals (unreachable defensive branches, hardware drivers) are pinned in
# scripts/coverage_baseline.txt.  Any regression below the floor fails the job.
BASELINE="scripts/coverage_baseline.txt"
fail=0

while read -r module pct; do
  [ -z "$module" ] && continue
  floor="$(awk -v m="$module" '$1 == m { print $2; exit }' "$BASELINE")"
  floor="${floor:-100}"
  if [ "$pct" -lt "$floor" ]; then
    printf 'COVERAGE REGRESSION: %s = %s%% < floor %s%%\n' "$module" "$pct" "$floor" >&2
    fail=1
  fi
done < "$SUMMARY"

# defensive: a baseline module that no longer appears in the summary
while read -r module _floor; do
  [ -z "$module" ] && continue
  case "$module" in \#*) continue ;; esac
  if ! awk -v m="$module" '$1 == m { found=1 } END { exit !found }' "$SUMMARY"; then
    printf 'COVERAGE REGRESSION: %s missing from summary (baseline floor %s)\n' "$module" "${_floor:-?}" >&2
    fail=1
  fi
done < "$BASELINE"

exit "$fail"
