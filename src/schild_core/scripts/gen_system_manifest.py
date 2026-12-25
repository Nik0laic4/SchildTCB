#!/usr/bin/env python3
"""Generate a draft system_manifest.toml from the source tree + tier_manifest.toml.

Stage-0 inventory generator: scans .ads units and .adb-only "main" units, determines
platform / SPARK_Mode / tier / witness, and marks same-name units across trees as
`twin = true` (byte-identical) or `counterpart = true` (same name, different content).
Shared-role units (root task) get `role = "root_task"`. Dumb stdlib only.

Usage: python3 scripts/gen_system_manifest.py > system_manifest.toml
"""
import os
import re
import sys
from collections import Counter

try:
    import tomllib  # Python 3.11+
except ImportError:
    import tomli as tomllib

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
TIER = os.path.join(ROOT, "src", "tier_manifest.toml")

# source dir -> (platform, kind)
DIRS = [
    (os.path.join(ROOT, "src"), "t580", "core"),
    (os.path.join(ROOT, "src", "01_hardware"), "t580", "platform"),
    (os.path.join(ROOT, "src", "02_security"), "t580", "core"),
    (os.path.join(ROOT, "src", "03_crypto"), "t580", "core"),
    (os.path.join(ROOT, "src", "04_userland"), "t580", "optional"),
    (os.path.join(ROOT, "tools", "sel4", "src"), "t580", "core"),
    (os.path.join(ROOT, "arm64", "ada"), "pi4", "platform"),
]

# logical role shared by name-mismatched compilation units (Q1 review decision)
ROLE = {
    "schildroottask": "root_task",
    "schildarmroottask": "root_task",
}

# twin plan (Q3 review): canonical instance + where shared twins should live.
# shared_target = None -> "dedup now" (drop the mirror); else "move to shared dir".
TWIN_PLAN = {
    "schildbadgeepoch":        {"canonical": "src/02_security", "shared_target": None},
    "schildpassivedispatcher": {"canonical": "src/02_security", "shared_target": None},
    "schildtokenbucket":       {"canonical": "src/02_security", "shared_target": None},
    "schildipcmr":             {"canonical": "arm64/ada", "shared_target": "src/common"},
    "schildipcmrc":            {"canonical": "arm64/ada", "shared_target": "src/common"},
}


def norm(name: str) -> str:
    return name.lower().replace("_", "").replace("-", "")


def spark_of(path: str) -> str:
    """SPARK_Mode from a file, or None if unspecified."""
    if not os.path.isfile(path):
        return None
    txt = open(path, encoding="utf-8", errors="replace").read()
    m = re.search(r"SPARK_Mode\s*=>\s*(On|Off)", txt)
    if m:
        return m.group(1)
    m = re.search(r"pragma\s+Spark_Mode\s*\(\s*(On|Off)\s*\)", txt)
    if m:
        return m.group(1)
    return "?"


def main() -> None:
    with open(TIER, "rb") as f:
        tm = tomllib.load(f)

    tier_a = {norm(u) for u in tm["tier_a"]["units"]}
    tier_a_seams = {norm(u) for u in tm["tier_a"]["seams"]["units"]}
    tier_b = {norm(k): v for k, v in tm["tier_b"]["units"].items()}
    platform_over = {norm(k): v for k, v in tm.get("platform", {}).items()}

    # (norm_name, unit, dir, plat, kind, files, spark, ads_path)
    units = []
    for d, plat, kind in DIRS:
        if not os.path.isdir(d):
            continue
        ads_names = {f[:-4] for f in os.listdir(d) if f.endswith(".ads")}

        for fn in sorted(os.listdir(d)):
            if not fn.endswith(".ads"):
                continue
            unit = fn[:-4]
            ads = os.path.join(d, fn)
            adb = os.path.join(d, unit + ".adb")
            s_ads = spark_of(ads)
            s_adb = spark_of(adb)
            spark = s_ads
            if s_adb and s_adb != s_ads:
                spark = f"{s_ads} (spec) / {s_adb} (body)"
            files = [fn] + ([unit + ".adb"] if os.path.isfile(adb) else [])
            content = open(ads, "rb").read() + (open(adb, "rb").read() if os.path.isfile(adb) else b"")
            units.append((norm(unit), unit, d, plat, kind, files, spark, content))

        for fn in sorted(os.listdir(d)):
            if not fn.endswith(".adb"):
                continue
            unit = fn[:-4]
            if unit in ads_names:
                continue
            content = open(os.path.join(d, fn), "rb").read()
            units.append((norm(unit), unit, d, plat, "main", [fn], spark_of(os.path.join(d, fn)), content))

        # C / ASM shims (raw C/assembly; kind = "shim", spark n/a)
        for fn in sorted(os.listdir(d)):
            if not fn.endswith((".c", ".S")):
                continue
            unit = fn[:-2]
            content = open(os.path.join(d, fn), "rb").read()
            units.append((norm(unit), unit, d, plat, "shim", [fn], "—", content))

    counts = Counter(n for n, *_ in units)

    # twin (byte-identical .ads) vs counterpart (same name, different content)
    def rel_of(name_norm):
        by = [u for u in units if u[0] == name_norm]
        if len(by) < 2:
            return None
        contents = {u[7] for u in by}
        if len(contents) <= 1:
            return "twin"
        return "counterpart"

    out = []
    out.append("# system_manifest.toml — draft (Stage-0 inventory, 2026-12-25)")
    out.append("# Generated by scripts/gen_system_manifest.py; review before use.")
    out.append("# tier: A | A-seam | B | C (C = unlisted in tier_manifest)")
    out.append("# twin = same name, byte-identical; counterpart = same name, different content; role = shared logical role")
    out.append("")

    for n, unit, d, plat, kind, files, spark, ads in units:
        if n in tier_a:
            tier, body, witness = "A", None, None
        elif n in tier_a_seams:
            tier, body, witness = "A-seam", "off", None
        elif n in tier_b:
            tier, body, witness = "B", tier_b[n].get("body"), tier_b[n].get("witness")
        else:
            tier, body, witness = "C", None, None

        p = platform_over.get(n, plat)
        rel = os.path.relpath(d, ROOT)
        dup = rel_of(n)
        role = ROLE.get(n)
        plan = TWIN_PLAN.get(n)

        out.append("[[module]]")
        out.append(f'name = "{unit}"')
        out.append(f'kind = "{kind}"')
        out.append(f'tier = "{tier}"')
        if body:
            out.append(f'body = "{body}"')
        if role:
            out.append(f'role = "{role}"')
        out.append(f'platform = "{p}"')
        if dup == "twin":
            out.append("identical = true")
            if plan:
                if rel == plan["canonical"]:
                    out.append("canonical = true")
                else:
                    out.append("mirror = true")
                if plan.get("shared_target"):
                    out.append(f'shared_target = "{plan["shared_target"]}"')
        elif dup == "counterpart":
            out.append("counterpart = true")
        out.append(f'spark = "{spark}"')
        if witness:
            out.append(f'witness = "{witness}"')
        out.append(f'dir = "{rel}"')
        out.append(f'files = {files!r}'.replace("'", '"'))
        out.append("")

    sys.stdout.write("\n".join(out))


if __name__ == "__main__":
    main()
