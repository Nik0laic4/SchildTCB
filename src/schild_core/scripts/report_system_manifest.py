#!/usr/bin/env python3
"""Report system_manifest ↔ build-script drift (H67 + tier drift).

Cross-references the units the build compiles — shell scripts (build_rt.sh x86,
build_root.sh arm64) AND gprbuild projects (schild_core.gpr, verify.gpr, arm64
prove_*.gpr) — against the system_manifest.toml tier, and prints:
  D1: build marks a unit "(proved)" but the manifest has no B/on_proved entry
  D2: unit is compiled but its manifest tier is C (B-candidates)
  D3: manifest tier A/A-seam/B but the unit is not compiled by any build source

Usage: python3 scripts/report_system_manifest.py [--check]
  --check: exit 1 when D1 or D3 drift is present (CI gate)
"""
import os
import re
import sys

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
MANIFEST = os.path.join(ROOT, "src", "system_manifest.toml")
BUILD_X86 = os.path.join(ROOT, "tools", "sel4", "build_rt.sh")
BUILD_ARM = os.path.join(ROOT, "arm64", "ada", "build_root.sh")
GPRS = [
    os.path.join(ROOT, "schild_core.gpr"),
    os.path.join(ROOT, "schild_core_proof.gpr"),
    os.path.join(ROOT, "verify.gpr"),
    os.path.join(ROOT, "prove_fs.gpr"),
    os.path.join(ROOT, "arm64", "ada", "prove_net.gpr"),
    os.path.join(ROOT, "arm64", "ada", "prove_core.gpr"),
    os.path.join(ROOT, "arm64", "ada", "prove_kat.gpr"),
]


def norm(name: str) -> str:
    return name.lower().replace("_", "").replace("-", "")


def extract(script: str):
    """Return (unit_norms, proved_unit_norms) from a shell build script."""
    units, proved = set(), set()
    if not os.path.isfile(script):
        return units, proved
    txt = open(script, encoding="utf-8", errors="replace").read()
    for m in re.finditer(r'([a-zA-Z][a-zA-Z0-9_]+)\.(adb|c|S)\b', txt):
        units.add(norm(m.group(1)))
    for m in re.finditer(r'(?:^|\s)(?:\.\./)*[\w/]+/([a-zA-Z][a-zA-Z0-9_]+)\s*\\?\s*$', txt, re.M):
        units.add(norm(m.group(1)))
    # "(proved)" comment -> the unit name in a following .adb reference
    lines = txt.split("\n")
    for i, line in enumerate(lines):
        if "(proved)" not in line:
            continue
        for j in range(i, min(i + 4, len(lines))):
            m = re.search(r'([a-zA-Z][a-zA-Z0-9_]+)\.adb', lines[j])
            if m:
                proved.add(norm(m.group(1)))
                break
    return units, proved


def extract_gpr(gpr: str):
    """Return unit_norms referenced by a gprbuild project (with + Main)."""
    units = set()
    if not os.path.isfile(gpr):
        return units
    txt = open(gpr, encoding="utf-8", errors="replace").read()
    for m in re.finditer(r'with\s+"([A-Za-z0-9_.]+)"', txt):
        units.add(norm(m.group(1).split(".")[0]))
    for m in re.finditer(r'Main\s+use\s*\(\s*"([a-zA-Z0-9_]+)"', txt):
        units.add(norm(m.group(1)))
    return units


def extract_gpr_dirs(gpr: str):
    """Source_Dirs (resolved relative to ROOT) from a gprbuild project."""
    if not os.path.isfile(gpr):
        return set()
    rel_base = os.path.relpath(os.path.dirname(gpr), ROOT)
    dirs = set()
    txt = open(gpr, encoding="utf-8", errors="replace").read()
    for m in re.finditer(r'for\s+Source_Dirs\s+use\s*\((.*?)\);', txt, re.S):
        for d in re.findall(r'"([^"]+)"', m.group(1)):
            dirs.add(os.path.normpath(os.path.join(rel_base, d)))
    return dirs


def main() -> None:
    check = "--check" in sys.argv
    manifest = {}  # norm -> (name, tier, dir)
    txt = open(MANIFEST, encoding="utf-8").read()
    for b in txt.split("[[module]]")[1:]:
        name = re.search(r'name = "(.*?)"', b).group(1)
        tier = re.search(r'tier = "(.*?)"', b).group(1)
        d = re.search(r'dir = "(.*?)"', b)
        manifest[norm(name)] = (name, tier, d.group(1) if d else "")

    xu, xp = extract(BUILD_X86)
    au, ap = extract(BUILD_ARM)
    built = xu | au
    # build artifacts under obj/ that are not source units (e.g. child_elf.S)
    built -= {"childelf"}
    gpr_dirs = set()
    for g in GPRS:
        built |= extract_gpr(g)
        gpr_dirs |= extract_gpr_dirs(g)

    d1 = []
    print("== D1: build-скрипт зовёт «proved», а в манифесте нет B (drift) ==")
    for u in sorted(xp | ap):
        rec = manifest.get(u)
        t = rec[1] if rec else "ABSENT"
        if t != "B":
            d1.append(u)
            print(f"  {u:28s} build=proved, manifest={t}")

    print("\n== D2: собирается, но tier C (кандидаты в B / H67) ==")
    for u in sorted(built):
        rec = manifest.get(u)
        if rec is None:
            print(f"  {u:28s} ABSENT (не в манифесте)")
        elif rec[1] == "C":
            print(f"  {u:28s} tier C (built)")

    d3 = []
    print("\n== D3: tier A/A-seam/B, но НЕ собирается ни одним build-источником ==")
    for n, (name, tier, d) in sorted(manifest.items()):
        if tier in ("A", "A-seam", "B") and n not in built and d not in gpr_dirs:
            d3.append(name)
            print(f"  {name:32s} tier {tier}")

    if check and (d1 or d3):
        print(f"\nDRIFT: D1={len(d1)} D3={len(d3)} (see above)", file=sys.stderr)
        sys.exit(1)


if __name__ == "__main__":
    main()
