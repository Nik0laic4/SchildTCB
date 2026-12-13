#!/usr/bin/env python3
"""Stub-refutation (Gate 2, "leg 1" of the three-legged witness).

For a unit, replace its body with a garbage/null body (out params unassigned,
functions return 0/False) and run gnatprove on that substituted tree.  A Post
that STILL proves on the garbage body does not constrain the output -> it is a
vacuous (unsound, R-2) contract.

Usage:
  stub_refutation.py UNIT [UNIT ...]      refute specific units
  stub_refutation.py --all                refute Tier A + Tier B on_proved units

Exit 0 = every Post was refuted by the garbage body (good); exit 1 = a vacuous
Post survived, or a stub failed to build/prove.
"""
import os
import re
import shutil
import subprocess
import sys
import tomllib

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
SRC = os.path.join(ROOT, "src")
GNATPROVE = os.path.expanduser(
    "~/.local/share/alire/releases/gnatprove_14.1.1_f6ca6f8c/bin/gnatprove")
TMP = "/tmp/schild_stub"


def find_unit(name):
    for root, _, files in os.walk(SRC):
        if name + ".ads" in files:
            return os.path.join(root, name + ".ads")
    return None


def strip_comments(text):
    return re.sub(r"--.*$", "", text, flags=re.M)


def unit_pkg(spec):
    m = re.search(r"\bpackage\s+([A-Za-z0-9_]+)\s+with", spec) or \
        re.search(r"\bpackage\s+([A-Za-z0-9_]+)\s+is", spec)
    return m.group(1) if m else None


def extract_subprograms(spec):
    spec = strip_comments(spec)
    out = []
    # Match only the declaration head (name + params + optional return type),
    # not the trailing Pre/Post aspects (those live in the spec, not the body).
    for m in re.finditer(
            r"\b(procedure|function)\s+([A-Za-z0-9_]+)\s*(\([^)]*\))?"
            r"\s*(return\s+[A-Za-z0-9_\.]+)?", spec):
        kind, name = m.group(1), m.group(2)
        params = m.group(3) or ""
        ret = m.group(4) or ""
        out.append((kind, name, params.strip(), ret.strip()))
    return out


def garbage_body(kind, name, params, ret):
    if kind == "function":
        ret_t = ret.split()[-1] if ret else "Natural"
        val = "False" if ret_t == "Boolean" else "0"
        return f"   function {name}{params} return {ret_t} is begin return {val}; end {name};\n"
    # procedure: leave out/in-out params unassigned (the garbage refutation).
    return f"   procedure {name}{params} is begin null; end {name};\n"


def build_stub(name):
    ads = find_unit(name)
    if not ads:
        return None
    spec = open(ads, encoding="utf-8", errors="ignore").read()
    pkg = unit_pkg(spec)
    if not pkg:
        return None
    subs = extract_subprograms(spec)
    lines = [f"package body {pkg} with SPARK_Mode => On is"]
    for kind, sn, params, rest in subs:
        lines.append(garbage_body(kind, sn, params, rest))
    lines.append(f"end {pkg};")
    return ("\n".join(lines) + "\n"), len(subs)


def manifest_units():
    man = tomllib.load(open(os.path.join(SRC, "tier_manifest.toml"), "rb"))
    units = list(man["tier_a"]["units"])
    for u, d in man.get("tier_b", {}).get("units", {}).items():
        if d.get("mode") == "on_proved":
            units.append(u.lower())
    return units


def prove_with_stub(name):
    """Substitute the unit's body with the garbage stub and run gnatprove.
    Returns (verdict_text, n_subprograms)."""
    ads = find_unit(name)
    if not ads:
        return f"{name}.ads not found", 0
    stub, n = build_stub(name)
    if stub is None:
        return "stub generation failed", 0

    if os.path.exists(TMP):
        shutil.rmtree(TMP)
    os.makedirs(os.path.join(TMP, "src"))
    # Full-tree copy (specs of every dependency must remain visible).
    for d in os.listdir(SRC):
        s = os.path.join(SRC, d)
        d2 = os.path.join(TMP, "src", d)
        if os.path.isdir(s):
            shutil.copytree(s, d2, ignore=shutil.ignore_patterns("*.adb"))
        else:
            shutil.copy2(s, d2)
    # Drop the unit's real body + write the garbage stub.
    for root, _, files in os.walk(os.path.join(TMP, "src")):
        for f in files:
            if f == name + ".adb":
                os.remove(os.path.join(root, f))
    open(os.path.join(TMP, "src", "02_security", name + ".adb"), "w").write(stub)

    gpr = f"""project Stub is
   for Source_Dirs use ("src", "src/01_hardware", "src/02_security",
                        "src/03_crypto", "src/04_userland");
   for Object_Dir use "obj";
   package Prove is
      for Proof_Switches ("Ada") use ("--report=all", "--level=4", "--mode=all", "--timeout=40");
   end Prove;
end Stub;
"""
    open(os.path.join(TMP, "stub.gpr"), "w").write(gpr)
    os.makedirs(os.path.join(TMP, "obj"), exist_ok=True)
    r = subprocess.run(
        [GNATPROVE, "-P", os.path.join(TMP, "stub.gpr"), "-u", name, "--warnings=continue"],
        capture_output=True, text=True, cwd=TMP, timeout=240)
    return (r.stdout + r.stderr), n


def main():
    units = sys.argv[1:]
    if not units or units == ["--all"]:
        units = manifest_units()
    vacuous = 0
    for u in units:
        name = u.lower()
        text, n = prove_with_stub(name)
        # A garbage body that still satisfies a Post shows up as "proved" with
        # 0 unproved checks for that subprogram; a real Post shows "not proved"
        # (precondition/Post not established).  We flag the former.
        if "not proved" not in text and "might fail" not in text and \
           "unproved" not in text and n > 0:
            print(f"VACUOUS?: {name}: garbage body still proves (R-2 suspect)")
            vacuous += 1
        else:
            print(f"refuted OK: {name}: Post does not survive the garbage body")
    return 1 if vacuous else 0


if __name__ == "__main__":
    sys.exit(main())
