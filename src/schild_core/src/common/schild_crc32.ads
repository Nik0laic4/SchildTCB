-- Copyright (C) 2026 Aleksandr Irganov
-- SPDX-License-Identifier: GPL-2.0-only

-- Schild TCB — CRC-32/ISO-HDLC (reflected polynomial 0xEDB88320).
-- Extracted from Schild_Fs_Core so the FS block I/O layer (05_fs) can depend
-- on the integrity primitive without pulling the whole userland layer into its
-- proof project.  Schild_Fs_Core will be refactored to use this package.

with Interfaces; use Interfaces;

package Schild_Crc32 with SPARK_Mode => On is

   type Block_Buf is array (0 .. 511) of Unsigned_8;

   function CRC32 (Data : Block_Buf; Len : Natural) return Unsigned_32
     with Pre => Len <= 512;

end Schild_Crc32;
