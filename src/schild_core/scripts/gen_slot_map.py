#!/usr/bin/env python3
# =============================================================================
# Schild TCB — CSpace slot-map generator.
#
# Reads the single source of truth (tools/sel4/src/slot_map.toml) and emits
# the Ada package tools/sel4/src/schild_slot_map.ads containing Slot_Base and
# every Xxx_Slot : constant Cap_Ref := Slot_Base + N.  Placement is therefore
# DATA, not a hand-maintained list, so a duplicate/collision is rejected here
# at generation time instead of surfacing as a runtime "Slot #N non-empty".
#
# No third-party dependencies (Python >= 3.11 stdlib tomllib).  Exit 0 on
# success; non-zero with a clear message on a malformed or colliding manifest.
# =============================================================================
import os
import sys

try:
    import tomllib
except ImportError:  # pragma: no cover - Python < 3.11 fallback
    try:
        import tomli as tomllib  # type: ignore
    except ImportError:
        sys.stderr.write("ERROR: needs Python 3.11+ (tomllib) or the tomli package\n")
        sys.exit(2)


# Paths are resolved relative to THIS script so the generator works regardless
# of the current working directory (build_rt.sh runs it from tools/sel4, the
# verify loop runs it from src/schild_core).
SCRIPT_DIR = os.path.dirname(os.path.abspath(__file__))
SEL4_SRC = os.path.normpath(os.path.join(SCRIPT_DIR, "..", "tools", "sel4", "src"))
DEFAULT_MANIFEST = os.path.join(SEL4_SRC, "slot_map.toml")
DEFAULT_OUTPUT = os.path.join(SEL4_SRC, "schild_slot_map.ads")

HEADER = """-- =============================================================================
-- Schild TCB — Root-task CSpace slot map (GENERATED — DO NOT EDIT).
--
-- Source of truth: tools/sel4/src/slot_map.toml.
-- Regenerate with: python3 scripts/gen_slot_map.py
--
-- The root CNode is 2^19 slots (524288).  Every dynamically-created object is
-- placed at a slot >= Slot_Base so it can never collide with the boot-time
-- untyped-cap region.  This package holds ONLY the data (Slot_Base + offsets);
-- the mechanism (retype/map/mint) stays in Schild_Sel4_Syscall.
-- =============================================================================

with Interfaces; use Interfaces;

package Schild_Slot_Map
  with SPARK_Mode => On
is
   subtype Cap_Ref is Unsigned_64;

   Slot_Base : constant Cap_Ref := {slot_base};

"""


def _is_valid_ada_identifier(name: str) -> bool:
    if not name or not (name[0].isalpha() or name[0] == "_"):
        return False
    return all(c.isalnum() or c == "_" for c in name)


def load_manifest(path: str):
    with open(path, "rb") as f:
        data = tomllib.load(f)

    if "slot_base" not in data:
        raise ValueError(f"{path}: missing required top-level 'slot_base'")
    slot_base = data["slot_base"]
    if not isinstance(slot_base, int) or slot_base < 0:
        raise ValueError(f"{path}: 'slot_base' must be a non-negative integer")

    raw_slots = data.get("slot", None)
    if not isinstance(raw_slots, list) or not raw_slots:
        raise ValueError(f"{path}: expected at least one [[slot]] table")

    slots = []
    for i, s in enumerate(raw_slots):
        name = s.get("name")
        offset = s.get("offset")
        note = s.get("note", "")
        if not isinstance(name, str) or not _is_valid_ada_identifier(name):
            raise ValueError(f"{path}: slot[{i}] has invalid 'name' ({name!r})")
        if not isinstance(offset, int) or offset < 0:
            raise ValueError(f"{path}: slot '{name}' has invalid 'offset' ({offset!r})")
        if not isinstance(note, str):
            raise ValueError(f"{path}: slot '{name}' has non-string 'note'")
        slots.append((name, offset, note))

    return slot_base, slots


def validate(slots):
    seen_names = {}
    seen_offsets = {}
    errors = []
    for name, offset, _ in slots:
        if name in seen_names:
            errors.append(f"duplicate slot name '{name}' (offsets {seen_names[name]} and {offset})")
        else:
            seen_names[name] = offset
        if offset in seen_offsets:
            errors.append(
                f"duplicate slot offset +{offset} "
                f"(names '{seen_offsets[offset]}' and '{name}')")
        else:
            seen_offsets[offset] = name
    if errors:
        raise ValueError("\n".join(errors))


def render(slot_base: int, slots) -> str:
    width = max(len(n) for n, _, _ in slots)
    lines = [HEADER.format(slot_base=slot_base).rstrip("\n")]
    lines.append("")
    for name, offset, note in slots:
        comment = f"   -- {note}" if note else ""
        lines.append(
            f"   {name:<{width}} : constant Cap_Ref := Slot_Base + {offset};{comment}"
        )
    lines.append("")
    lines.append("end Schild_Slot_Map;")
    return "\n".join(lines) + "\n"


def main(argv):
    manifest = argv[1] if len(argv) > 1 else DEFAULT_MANIFEST
    output = argv[2] if len(argv) > 2 else DEFAULT_OUTPUT

    if not os.path.isfile(manifest):
        sys.stderr.write(f"ERROR: manifest not found: {manifest}\n")
        return 1

    try:
        slot_base, slots = load_manifest(manifest)
        validate(slots)
    except (ValueError, tomllib.TOMLDecodeError) as exc:
        sys.stderr.write(f"ERROR: invalid slot manifest {manifest}\n{exc}\n")
        return 1

    text = render(slot_base, slots)
    tmp = output + ".tmp"
    with open(tmp, "w") as f:
        f.write(text)
    os.replace(tmp, output)
    print(f"generated {output} ({len(slots)} slots, slot_base={slot_base})")
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv))
