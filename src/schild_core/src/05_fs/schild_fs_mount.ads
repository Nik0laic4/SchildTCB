-- Copyright (C) 2026 Aleksandr Irganov
-- SPDX-License-Identifier: GPL-2.0-only

-- Schild TCB — FS v1: mount checker (step 3, recovery entry).
--
-- Crash-consistency's recovery: on mount, choose the active A/B slot — the one
-- whose root sector carries a valid checksum and, among valid roots, the highest
-- generation.  The tree's own validity then follows from Root_Invariant, which
-- Commit maintains.
--
-- Root sector format (concrete): byte 0 = tree root; bytes 1..8 = generation
-- (64-bit big-endian); bytes 508..511 = CRC32 checksum tail (Schild_Fs_Blockio).

with Interfaces;         use Interfaces;
with Schild_Disk_Model;  use Schild_Disk_Model;
with Schild_Fs_Blockio;  use Schild_Fs_Blockio;
with Schild_Fs_Root_Model; use Schild_Fs_Root_Model;

package Schild_Fs_Mount with SPARK_Mode => On is

   -- Decode the 64-bit generation from bytes 1..8 (big-endian).
   function Decode_Generation (S : Sector) return Generation
     with Post => Decode_Generation'Result =
       Generation (Shift_Left (Unsigned_64 (S (1)), 56) or
                   Shift_Left (Unsigned_64 (S (2)), 48) or
                   Shift_Left (Unsigned_64 (S (3)), 40) or
                   Shift_Left (Unsigned_64 (S (4)), 32) or
                   Shift_Left (Unsigned_64 (S (5)), 24) or
                   Shift_Left (Unsigned_64 (S (6)), 16) or
                   Shift_Left (Unsigned_64 (S (7)), 8) or
                   Unsigned_64 (S (8)));

   -- Pure 2-sector choice: pick the root sector with a valid checksum and the
   -- highest generation.  This is the reusable core for the concrete daemon,
   -- which reads the two root sectors and calls this (the NVMe I/O stays in an
   -- Off wrapper; this function is proved).
   function Mount_Choose (Sa, Sb : Sector) return Root_Slot
     with Pre  => Is_Valid (Sa) or Is_Valid (Sb),
          Post => (Mount_Choose'Result = A
                     and then Is_Valid (Sa)
                     and then (if Is_Valid (Sb)
                               then Decode_Generation (Sa) >= Decode_Generation (Sb)))
                  or else
                  (Mount_Choose'Result = B
                     and then Is_Valid (Sb)
                     and then (if Is_Valid (Sa)
                               then Decode_Generation (Sb) >= Decode_Generation (Sa)));

   -- Mount: choose the active slot.  Pre: at least one root is checksum-valid.
   -- Post: the chosen root is checksum-valid, and its generation is >= the other
   -- root's generation whenever that one is also valid.
   function Mount (D : Durable_State) return Root_Slot
     with Pre  => Is_Valid (D.Content (Root_A_Block))
                  or Is_Valid (D.Content (Root_B_Block)),
          Post => Is_Valid (D.Content (Root_Block (Mount'Result)))
                  and (if Is_Valid (D.Content (Root_Block (Inactive (Mount'Result))))
                       then Decode_Generation (D.Content (Root_Block (Mount'Result)))
                            >= Decode_Generation (D.Content (Root_Block (Inactive (Mount'Result)))));

end Schild_Fs_Mount;
