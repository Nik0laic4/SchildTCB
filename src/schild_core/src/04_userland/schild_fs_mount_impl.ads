-- Copyright (C) 2026 Aleksandr Irganov
-- SPDX-License-Identifier: GPL-2.0-only

-- Concrete mount: the Off bridge between the proved Schild_Fs_Format.Mount_Choose
-- and the real NVMe I/O.  Reads the two root sectors (LBA 34/35) and returns the
-- active A/B slot.  This is the "provable half" of the FS daemon integration:
-- the choice logic is proved (Schild_Fs_Format), the NVMe read is the trusted seam.

with Schild_Fs_Format;

package Schild_Fs_Mount_Impl with SPARK_Mode => Off is

   procedure Mount (Active : out Schild_Fs_Format.Root_Slot; Success : out Boolean);

end Schild_Fs_Mount_Impl;
