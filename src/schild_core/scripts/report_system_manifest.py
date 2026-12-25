#!/usr/bin/env python3
"""Report system_manifest ↔ build-script drift (H67 + tier drift).

Cross-references the units the build scripts compile (build_rt.sh x86,
build_root.sh arm64) against the system_manifest.toml tier, and prints:
  D1: build script marks a unit "(proved)" but the manifest has no B/on_proved entry
  D2: unit is compiled but its manifest tier is C (B-candidates)
  D3: manifest tier A/A-seam/B but the unit is not compiled by either script

Usage: python3 scripts/report_system_manifest.py
"""
import os
import re
import sys

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
MANIFEST = os.path.join(ROOT, "src", "system_manifest.toml")
BUILD_X86 = os.path.join(ROOT, "tools", "sel4", "build_rt.sh")
BUILD_ARM = os.path.join(ROOT, "arm64", "ada", "build_root.sh")


def norm(name: str) -> str:
    return name.lower().replace("_", "").replace("-", "")


def extract(script: str):
    """Return (units, proved) from a build script."""
    units, proved = set(), set()
    if not os.path.isfile(script):
        return units, proved
    txt = open(script, encoding="utf-8", errors="replace").read()
    # basenames of path-qualified specs and .adb/.c/.S/.o references
    for m in re.finditer(r'([a-zA-Z][a-zA-Z0-9_]+)\.(adb|c|S|o)\b', txt):
        units.add(m.group(1))
    for m in re.finditer(r'(?:^|\s)(?:\.\./)*[\w/]+/([a-zA-Z][a-zA-Z0-9_]+)\s*\\?\s*$', txt, re.M):
        units.add(m.group(1))
    # "(proved)" comment on the preceding unit name
    for m in re.finditer(r'([a-zA-Z][a-zA-Z0-9_]+)[^\n]{0,60}\(proved\)', txt):
        proved.add(m.group(1))
    return units, proved


def main() -> None:
    manifest = {}  # norm -> (name, tier)
    txt = open(MANIFEST, encoding="utf-8").read()
    for b in txt.split("[[module]]")[1:]:
        name = re.search(r'name = "(.*?)"', b).group(1)
        tier = re.search(r'tier = "(.*?)"', b).group(1)
        manifest[norm(name)] = (name, tier)

    xu, xp = extract(BUILD_X86)
    au, ap = extract(BUILD_ARM)
    built = xu | au

    print("== D1: build-скрипт зовёт «proved», а в манифесте нет B (drift) ==")
    for u in sorted(xp | ap):
        rec = manifest.get(norm(u))
        t = rec[1] if rec else "ABSENT"
        if t != "B":
            print(f"  {u:28s} build=proved, manifest={t}")

    print("\n== D2: собирается, но tier C (кандидаты в B / H67) ==")
    for u in sorted(built):
        rec = manifest.get(norm(u))
        if rec is None:
            print(f"  {u:28s} ABSENT (не в манифесте)")
        elif rec[1] == "C":
            print(f"  {u:28s} tier C (built)")

    print("\n== D3: tier A/A-seam/B, но НЕ собирается ни одним скриптом (орфаны) ==")
    for n, (name, tier) in sorted(manifest.items()):
        if tier in ("A", "A-seam", "B") and norm(name) not in built:
            print(f"  {name:32s} tier {tier}")


if __name__ == "__main__":
    main()
