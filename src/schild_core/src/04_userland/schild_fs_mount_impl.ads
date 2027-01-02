-- Copyright (C) 2026 Aleksandr Irganov
-- SPDX-License-Identifier: GPL-2.0-only

-- Concrete mount: the Off bridge between the proved Schild_Fs_Format.Mount_Choose
-- and the real NVMe I/O.  Reads the two root sectors (LBA 34/35) and returns the
-- active A/B slot.  This is the "provable half" of the FS daemon integration:
-- the choice logic is proved (Schild_Fs_Format), the NVMe read is the trusted seam.

with Interfaces; use Interfaces;
with Schild_Fs_Format;

package Schild_Fs_Mount_Impl with SPARK_Mode => Off is

   procedure Mount (Active : out Schild_Fs_Format.Root_Slot; Success : out Boolean);

   -- Format the empty CoW root: write a valid root sector (tree root 0,
   -- generation 0) to both slots (LBA 34/35) and flush.
   procedure Format_Root (Success : out Boolean);

   -- Mount, then decode the tree root of the active slot.
   procedure Read_Tree_Root (Active    : out Schild_Fs_Format.Root_Slot;
                             Tree_Root : out Unsigned_8;
                             Success   : out Boolean);

   -- Read block I (LBA 34 + I) via NVMe; Success iff the block reads valid.
   procedure Read_Block (I : Unsigned_8; B : out Schild_Fs_Format.Sector; Success : out Boolean);

   -- Write block I (LBA 34 + I) via NVMe (no flush — commit via Flush).
   procedure Write_Block (I : Unsigned_8; B : Schild_Fs_Format.Sector; Success : out Boolean);

   -- Flush pending NVMe writes to non-volatile media (the commit step).
   procedure Flush (Success : out Boolean);

   -- A/B commit: read the active slot, write the inactive slot with Tree_Root
   -- and generation+1, flush.  Mint-only: generation strictly increases.
   procedure Commit (Tree_Root : Unsigned_8; Success : out Boolean);

end Schild_Fs_Mount_Impl;
