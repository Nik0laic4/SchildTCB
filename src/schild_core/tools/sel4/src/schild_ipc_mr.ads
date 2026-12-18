-- Copyright (C) 2026 Aleksandr Irganov
-- SPDX-License-Identifier: GPL-2.0-only

-- =============================================================================
-- Schild TCB -- MR-marshalling layer for the seL4 IPC buffer (P5, first part).
--
-- GENET-LLR-10.5: one proved packing layer replacing the two duplicated trusted
-- C copies:
--   x86   schild_sel4_ipc.c  set_mr/set_ec  (b[MR_BASE+n], b[EXTRA_BASE+n])
--   arm64 sel4_mmio.c        set_mr/set_cap (ipc_buf[1+n], ipc_buf[122+n])
-- Both layouts agree: MR_BASE = 1, EXTRA_BASE = 122 (verified 2026-12-17).
-- The offsets are platform-neutral seL4 ABI constants; the C shim that
-- dereferences the actual buffer VA remains the trusted seam (a later step,
-- out of scope here: no C wiring in this part).
-- =============================================================================

with Interfaces; use Interfaces;

package Schild_IPC_MR with SPARK_Mode => On is

   --  IPC buffer word (seL4_Word = 64 bit on both x86_64 and AArch64).
   subtype Word is Interfaces.Unsigned_64;

   --  seL4 message-register layout: MR[N] lives at word offset MR_BASE + N,
   --  extra capabilities at EXTRA_BASE + N (seL4_MsgMaxLength = 120, so
   --  EXTRA_BASE = 120 + 2 = 122).  Platform-neutral: identical on x86_64
   --  and AArch64.
   MR_BASE    : constant := 1;
   EXTRA_BASE : constant := 122;

   --  A packed 32-word slice of the IPC buffer.  It models both the message-
   --  register window (MR[0..31]) and, via the same type, the extra-cap
   --  window (EC[0..31]).
   type MR_Window is array (0 .. 31) of Word;

   --  Bounded window index; no overflow is possible by construction.
   subtype MR_Index is Integer range 0 .. 31;

   --  Write one message-register word and leave the rest of the window intact.
   procedure Set_MR (W : in out MR_Window; N : MR_Index; V : Word)
     with Post => W (N) = V
                    and (for all I in MR_Index =>
                           (if I /= N then W (I) = W'Old (I)));

   --  Write one extra-capability word; identical frame contract.
   procedure Set_Extra (W : in out MR_Window; N : MR_Index; V : Word)
     with Post => W (N) = V
                    and (for all I in MR_Index =>
                           (if I /= N then W (I) = W'Old (I)));

end Schild_IPC_MR;
