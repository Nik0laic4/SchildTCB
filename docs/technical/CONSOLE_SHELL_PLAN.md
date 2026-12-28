# Interactive console (shell) — design decision

**Status:** decided (a future vector), **not started**. Sequencing: the former
prerequisite (fault-handler real fix, `Saved_IPC_Buf` memory-corruption shim) is
**satisfied** — `0ee9fe7` root-caused it as `.bss` aliasing and removed the shim
(the fault path is validated by the CONTAINMENT tests, 31/31).

## 1. What "passive" means here

The root task is a deliberate **MCS passive server (R15)**: it blocks on
`Recv(Service_EP)` while the daemons (MLS / NetServer / Config / FS) run as
separate ELF children (own VSpace + CSpace) and serve client Calls IRQ-driven.
"Passive" is the architecture, not a deficiency. What is actually missing is a
**human-facing input surface**: today the only input is the selftest and
client Calls, and the only output is UART markers.

## 2. Goal

Add a human-operated control surface that goes **through** the security model,
not around it. The point is not to make the root task "active", but to let an
operator inspect and steer the running system over the console.

## 3. Shape

A **console daemon**, a new ELF child with its own VSpace, built on the same
passive pattern as the other daemons:

- reads a UART line → parses a command → issues an IPC `Call` to the existing
  daemon that owns the operation (FS read/list, Config show, NetServer status);
- every dispatch goes through `Mls_Authorize_Op` (the MLS gate), never straight
  to a raw cap slot;
- unknown/malformed input is rejected, never executed.

This is a **client that Calls existing daemons**, not a new layer under the
kernel, so it does not widen the TCB.

## 4. Minimal command set (phase 1 — read-only)

| Command | Backing daemon op | Notes |
|---|---|---|
| `status` | root health | aggregate alive/ready |
| `fs-list` | FS daemon | directory listing |
| `fs-read <name>` | FS daemon | read a file |
| `config-show` | Config Daemon | committed config |
| `net-status` | NetServer | link / stack state |

Read-only first: no write path, no write-down surface. This proves the
"interactive control through the security model" pattern with minimum risk.

## 5. Security — link with H88

H88 (MLS IPC enforcement) is currently **partial**: `Role_FS_Server` is
registered but enforcement lives only in `mls_server.c`. An interactive input
that is not gated by MLS would be a new write-down bypass. Therefore:

- **Phase 1** — read-only console, all dispatches through `Mls_Authorize_Op`.
- **Phase 2** — finish H88 enforcement, then add write commands
  (`fs-write`, `config-set`) gated by the same MLS diode.

The console must never be able to reach a daemon without the MLS check.

## 6. Escalation footprint

A new daemon implies the usual escalation surface (AGENT_RULES §4.6): a new
ELF child, a new IPC contract, new cap slots. Slot allocation goes through
`check_slot_layout.sh`; no hardcoded physical ranges (the placement-fragility
class we are fixing elsewhere).

## 7. Explicitly not doing (yet)

- A full shell (arbitrary parser, scripting, job control) — too much surface
  before the security gate is complete.
- Direct kernel/syscall access from the console — contradicts the passive-server
  + MLS model.
- Any write/destructive command before H88 enforcement is real.

## 8. Order in the backlog

1. ~~fault-handler real fix~~ ✅ — `.bss` aliasing closed (`0ee9fe7`, shim removed);
2. console daemon phase 1 (read-only, through MLS);
3. H88 enforcement completion → console phase 2 (write commands).
