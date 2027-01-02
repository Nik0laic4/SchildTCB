-- Copyright (C) 2026 Aleksandr Irganov
-- SPDX-License-Identifier: GPL-2.0-only

-- Schild TCB — CoW filesystem daemon layer (Off).
--
-- The orchestration layer above Schild_Fs_Mount_Impl (NVMe I/O) and
-- Schild_Fs_Format (proved encode/decode): in-memory state (next-free block)
-- plus the filesystem operations (create/open).  Only the orchestration + I/O
-- is Off; the encode/decode/lookup/mount choice stays proved in
-- Schild_Fs_Format.  See START/SchildTCB_FS_v1_DAEMON_COW_DESIGN.md.

with Interfaces; use Interfaces;
with Schild_Fs_Format;

package Schild_CoW_Fs with SPARK_Mode => Off is

   -- Allocate the next free block (monotonic counter; blocks 0/1 = root slots,
   -- 2..255 = tree).  Fails once the 8-bit block space is exhausted.
   procedure Allocate (Block : out Unsigned_8; Success : out Boolean);

   -- Open a file by name: return the directory entry index (1..4), or 0 if not
   -- found (Success = False).  The handle is the entry index — stable across
   -- CoW writes (the inode block address changes, the entry does not).
   procedure Open (Name : Schild_Fs_Format.Entry_Name;
                   Handle : out Unsigned_8; Success : out Boolean);

   -- Create a file: allocate one data block + one inode block, copy-on-write
   -- the directory with a new entry (name -> inode), and commit the new root.
   procedure Create (Name : Schild_Fs_Format.Entry_Name;
                     Handle : out Unsigned_8; Success : out Boolean);

   -- Read the file's data payload (507 bytes).  Handle = directory entry index.
   procedure Read (Handle : Unsigned_8; Data : out Schild_Fs_Format.Data_Payload;
                   Success : out Boolean);

   -- CoW-write the file's data payload: allocate a new data + inode + directory,
   -- update the entry to the new inode, and commit.  Handle = entry index.
   procedure Write (Handle : Unsigned_8; Data : Schild_Fs_Format.Data_Payload;
                    Success : out Boolean);

end Schild_CoW_Fs;
