-- Copyright (C) 2026 Aleksandr Irganov
-- SPDX-License-Identifier: GPL-2.0-only

-- GENET proof extension, Phase 2: one's-complement checksums.  The IPv4 header
-- checksum is the complement of the folded big-endian 16-bit word sum.
with Schild_Net_Bytes; use Schild_Net_Bytes;
with Schild_Net_Core;  use Schild_Net_Core;
with Interfaces;       use Interfaces;

package Schild_Net_Checksum with SPARK_Mode => On is

   --  Number of 16-bit big-endian words addressable in one Byte_Array
   --  (Byte_Index = 0..2047 => 2048 bytes => at most 1024 words).  Bounding N
   --  here keeps 2*N inside the 32-bit machine integer, so the arithmetic in
   --  the Pre below cannot overflow and the provers terminate.
   subtype Word_Count is Natural range 0 .. 1024;

   --  Ghost spec: raw 32-bit sum of N big-endian words at Off (no fold).
   --  An expression function, so its recursive definition is transparent to
   --  the provers (callers can unfold it one step at a time).
   function Raw_Sum_Spec (B : Byte_Array; Off : Byte_Index; N : Word_Count)
     return Unsigned_32
   is
     (if N = 0 then 0
      else Raw_Sum_Spec (B, Off, N - 1)
           + Unsigned_32 (U16_Of (B, Off + 2 * (N - 1))))
   with Ghost,
        Pre => Off + 2 * N <= B'Last + 1,
        Subprogram_Variant => (Decreases => N);

   --  One's-complement fold (double fold, correct for any 32-bit sum).
   function Fold (S : Unsigned_32) return Unsigned_16
     with Post => Unsigned_32 (Fold'Result) <= 16#FFFF#;

   --  Checksum: complement of the folded sum over N words (2*N bytes).
   function Checksum (B : Byte_Array; Off : Byte_Index; N : Word_Count)
     return Unsigned_16
     with Pre  => Off + 2 * N <= B'Last + 1,
          Post => Checksum'Result = not Fold (Raw_Sum_Spec (B, Off, N));

   --  IPv4 header checksum over the fixed 20-byte header (10 words).
   function Ipv4_Header_Checksum (B : Byte_Array) return Unsigned_16
     with Pre  => B'Last >= 19,
          Post => Ipv4_Header_Checksum'Result = Checksum (B, 0, 10);

end Schild_Net_Checksum;
