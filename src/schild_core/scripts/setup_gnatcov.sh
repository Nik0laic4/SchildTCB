#!/usr/bin/env bash
# =============================================================================
# Schild TCB — install gnatcov 26.2 + build/register its Ada instrumentation
# runtime for the coverage CI job (and for a fresh host checkout).
#
# gnatcov's binary release ships the Ada runtime source under
# <prefix>/share/gnatcoverage/gnatcov_ada_rts, while `gnatcov setup` looks for
# it under gnatcov_rts; a stale gnatcov_rts from an earlier (2021) tree makes
# `setup` compile the wrong sources.  We remove any stale dir, symlink the new
# runtime in, build it, and emit the setup-config JSON that `gnatcov instrument`
# reads.
#
# Idempotent: safe to re-run.
# =============================================================================
set -euo pipefail

PREFIX="${ALIRE_PREFIX:-$HOME/.alire}"

# `gnatcov setup` builds the Ada runtime with gprbuild, which needs the GNAT
# compiler (gcc) AND gprbuild/gprinstall on PATH.  The alire toolchains ship
# these under ~/.local/share/alire/toolchains/<tool>_*/bin — NOT ~/.alire/bin —
# so put them on PATH explicitly and ahead of ~/.alire/bin.  Without this, a
# runner with no system GNAT toolchain (GitHub ubuntu-latest) fails with
# "can't find a toolchain ... language 'Ada'" / "gprbuild: cannot find gprbuild".
export PATH="$PREFIX/bin:$PATH"
GNAT_BIN="$(ls -1d "$HOME"/.local/share/alire/toolchains/gnat_native_*/bin 2>/dev/null | tail -1 || true)"
[ -n "$GNAT_BIN" ] && export PATH="$GNAT_BIN:$PATH"
GPR_BIN="$(ls -1d "$HOME"/.local/share/alire/toolchains/gprbuild_*/bin 2>/dev/null | tail -1 || true)"
[ -n "$GPR_BIN" ] && export PATH="$GPR_BIN:$PATH"

# 1. gnatcov tool (binary release).
if ! command -v gnatcov >/dev/null 2>&1; then
  alr -n install gnatcov_bin=26.2.1 --prefix="$PREFIX"
fi

# 2. runtime source: symlink gnatcov_rts -> gnatcov_ada_rts (remove any stale dir).
GCV_SHARE="$PREFIX/share/gnatcoverage"
if [ ! -L "$GCV_SHARE/gnatcov_rts" ]; then
  rm -rf "$GCV_SHARE/gnatcov_rts"
  ln -s gnatcov_ada_rts "$GCV_SHARE/gnatcov_rts"
fi

# 3. build + install the runtime (idempotent; gprinstall tolerates re-runs here).
gnatcov setup

# 4. setup-config JSON (the instrument reads it from <prefix>/share/share/gnatcov_rts).
TARGET="$(gcc -dumpmachine 2>/dev/null || echo x86_64-pc-linux-gnu)"
mkdir -p "$PREFIX/share/share/gnatcov_rts"
cat > "$PREFIX/share/share/gnatcov_rts/setup-config-gnatcov_rts.json" <<EOF
{
  "target": "$TARGET",
  "prefix": "$PREFIX",
  "runtime-dir": "$GCV_SHARE/gnatcov_rts",
  "runtime-name": "gnatcov_rts",
  "rts-profile": "full",
  "with-ada": true,
  "dump-channel": "bin-file",
  "dump-trigger": "atexit",
  "dump-filename-env-var": "GNATCOV_TRACE_FILE",
  "dump-filename-prefix": "gnatcov",
  "dump-filename-simple": false
}
EOF

echo "gnatcov ready: $(gnatcov --version 2>&1 | head -1)"
