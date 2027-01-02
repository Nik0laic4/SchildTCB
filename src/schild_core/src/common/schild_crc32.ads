-- Copyright (C) 2026 Aleksandr Irganov
-- SPDX-License-Identifier: GPL-2.0-only

-- Schild TCB — CRC-32/ISO-HDLC (reflected polynomial 0xEDB88320).
-- Extracted from Schild_Fs_Core so the FS block I/O layer (05_fs) can depend
-- on the integrity primitive without pulling the whole userland layer into its
-- proof project.  Schild_Fs_Core will be refactored to use this package.

with Interfaces; use Interfaces;

package Schild_Crc32 with SPARK_Mode => On is

   type Block_Buf is array (0 .. 511) of Unsigned_8;

   -- One byte step through the CRC32 state (the reflected 8-bit inner loop).
   function Step (Crc : Unsigned_32; Byte : Unsigned_8) return Unsigned_32;

   -- Ghost: the CRC state (before the final complement) after Len bytes.
   function State (Data : Block_Buf; Len : Natural) return Unsigned_32
     with Ghost, Pre => Len <= 512, Subprogram_Variant => (Decreases => Len);

   function CRC32 (Data : Block_Buf; Len : Natural) return Unsigned_32
     with Pre  => Len <= 512,
          Post => CRC32'Result = not State (Data, Len);

   -- Ghost frame lemma: CRC32 depends only on Data (0 .. Len-1).  Schild_Fs_Format
   -- uses it to prove that writing the 4-byte CRC tail (508..511) does not change
   -- Checksum (which reads only 0..507).
   procedure CRC32_Prefix_Frame (A, B : Block_Buf; Len : Natural)
     with Ghost,
          Pre  => Len <= 512 and then
                  (for all I in 0 .. Len - 1 => A (I) = B (I)),
          Post => CRC32 (A, Len) = CRC32 (B, Len);

end Schild_Crc32;
