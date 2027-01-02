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
with Schild_Fs_Format;   use Schild_Fs_Format;   -- Sector/Root_Slot/Generation/Is_Valid/Decode_Generation/Inactive
with Schild_Fs_Root_Model; use Schild_Fs_Root_Model;

package Schild_Fs_Mount with SPARK_Mode => On is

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
