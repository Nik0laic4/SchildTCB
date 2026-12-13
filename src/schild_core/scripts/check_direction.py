#!/usr/bin/env python3
"""On/Off direction rule (audit section 4.3).

An SPARK_Mode => Off body must not `with` an SPARK_Mode => On package that
declares a non-vacuous `Pre` (an Off body cannot prove a caller's Pre, so an
Off->On call is a hole unless the body is a declared trusted seam).

Seam allowlist = tier_a.seams + tier_b units with mode "off_ledgered"
(single source of truth: tier_manifest.toml).
"""
import os
import re
import sys
import tomllib

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
SRC = os.path.join(ROOT, "src")
# Scope: the security core only.  crypto/hardware/userland + tools/sel4 are the
# trusted/KAT-validated boundary where an Off->On call is the declared seam, not
# an unledgered hole.
SCOPES = [os.path.join(SRC, "02_security")]


def unit_name(path):
    return os.path.basename(path).rsplit(".", 1)[0].lower()


def is_off(text):
    return bool(re.search(r"SPARK_Mode\s*=>\s*Off", text)) or \
           bool(re.search(r"pragma\s+SPARK_Mode\s*\(\s*Off\s*\)", text, re.I))


def has_nontrivial_pre(text):
    # Strip Ada comments so a Pre inside a comment never counts.
    text = re.sub(r"--.*$", "", text, flags=re.M)
    for m in re.finditer(r"Pre\s*=>\s*([^\n;,]*)", text):
        rhs = m.group(1).strip()
        if rhs not in ("True", "False"):
            return True
    return False


def seam_allowlist():
    path = os.path.join(SRC, "tier_manifest.toml")
    man = tomllib.load(open(path, "rb"))
    seams = set(man.get("tier_a", {}).get("seams", {}).get("units", []))
    for u, d in man.get("tier_b", {}).get("units", {}).items():
        if d.get("mode") == "off_ledgered":
            seams.add(u)
    return {s.lower() for s in seams}


def scan(dirs, want_off, mode):
    out = {}
    for d in dirs:
        for root, _, files in os.walk(d):
            for f in files:
                if not f.endswith(mode):
                    continue
                p = os.path.join(root, f)
                try:
                    t = open(p, encoding="utf-8", errors="ignore").read()
                except OSError:
                    continue
                if is_off(t) == want_off:
                    out[unit_name(p)] = p
    return out


def main():
    seams = seam_allowlist()

    # On specs that declare a non-vacuous Pre.
    on_contracts = {}
    for d in SCOPES:
        for root, _, files in os.walk(d):
            for f in files:
                if not f.endswith(".ads"):
                    continue
                p = os.path.join(root, f)
                try:
                    t = open(p, encoding="utf-8", errors="ignore").read()
                except OSError:
                    continue
                if not is_off(t) and has_nontrivial_pre(t):
                    on_contracts[unit_name(p)] = p

    viol = 0
    for d in SCOPES:
        for root, _, files in os.walk(d):
            for f in files:
                if not f.endswith(".adb"):
                    continue
                p = os.path.join(root, f)
                try:
                    t = open(p, encoding="utf-8", errors="ignore").read()
                except OSError:
                    continue
                if not is_off(t):
                    continue
                body_unit = unit_name(p)
                if body_unit in seams:
                    continue  # declared trusted seam (shim/fs/crypto)
                body = re.sub(r"--.*$", "", t, flags=re.M)
                for w in re.findall(r"\bwith\s+([A-Za-z0-9_\.]+)\s*;", body):
                    wname = w.split(".")[-1].lower()
                    if wname in on_contracts and wname != body_unit:
                        print(f"DIRECTION: Off body {body_unit}.adb withs On "
                              f"{w} (non-vacuous Pre)")
                        viol += 1

    if viol:
        print(f"check_direction: {viol} violation(s)")
        return 1
    print("check_direction: PASS (0 Off->On withs of non-vacuous Pre)")
    return 0


if __name__ == "__main__":
    sys.exit(main())
