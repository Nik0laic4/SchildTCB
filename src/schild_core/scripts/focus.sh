#!/usr/bin/env bash
# Focus-prove a single module at Level 4 for fast iteration.
# Usage: scripts/focus.sh <module>    (run from $REPO/src/schild_core)
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
MOD="${1:?usage: scripts/focus.sh <module>}"

GP=$(ls -1d "$HOME"/.local/share/alire/releases/gnatprove_*/bin/gnatprove | head -1)
GNAT=$(ls -1d "$HOME"/.local/share/alire/toolchains/gnat_native_*/bin | head -1)
export PATH="$(dirname "$GP"):$GNAT:$PATH"

cat > /tmp/focus.gpr <<GPR
project Focus is
   for Source_Dirs use ("$ROOT/src", "$ROOT/src/01_hardware",
                        "$ROOT/src/02_security", "$ROOT/src/03_crypto",
                        "$ROOT/src/04_userland");
   for Object_Dir use "/tmp/focus_obj";
   for Main use ("$MOD.adb");
   package Compiler is
      for Default_Switches ("Ada") use ("-gnat2022", "-gnatwa");
   end Compiler;
end Focus;
GPR

rm -rf /tmp/focus_obj/gnatprove
gnatprove -P /tmp/focus.gpr --level=4 --mode=all --timeout=20
grep -c 'not proved' /tmp/focus_obj/gnatprove/gnatprove.out   # must be 0
