-- Copyright (C) 2026 Aleksandr Irganov
-- SPDX-License-Identifier: GPL-2.0-only

-- Schild TCB — CoW filesystem daemon layer (Off).
--
-- The orchestration layer above Schild_Fs_Mount_Impl (NVMe I/O) and
-- Schild_Fs_Format (proved encode/decode): in-memory state (next-free block,
-- mount flag) plus the filesystem operations (create/open/read/write).  Only
-- the orchestration + I/O is Off; the encode/decode/lookup/mount choice stays
-- proved in Schild_Fs_Format.  See START/SchildTCB_FS_v1_DAEMON_COW_DESIGN.md.

with Interfaces; use Interfaces;

package Schild_CoW_Fs with SPARK_Mode => Off is

   -- Allocate the next free block (monotonic counter; blocks 0/1 = root slots,
   -- 2..255 = tree).  Fails once the 8-bit block space is exhausted.
   procedure Allocate (Block : out Unsigned_8; Success : out Boolean);

end Schild_CoW_Fs;
