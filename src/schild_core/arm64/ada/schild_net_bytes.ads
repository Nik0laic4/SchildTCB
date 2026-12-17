-- Copyright (C) 2026 Aleksandr Irganov
-- SPDX-License-Identifier: GPL-2.0-only

-- GENET proof extension, Phase 1 (GENET-HLR-14): byte-level big-endian
-- primitives, moved out of the C wrapper (schild_net_core_c) into SPARK to
-- narrow the trusted seam.
with Schild_Net_Core; use Schild_Net_Core;
with Interfaces;      use Interfaces;

package Schild_Net_Bytes with SPARK_Mode => On is

   --  Big-endian U16 combination of two bytes.
   function U16_Of (B : Byte_Array; Off : Byte_Index) return Unsigned_16
     with Pre  => Off >= B'First and Off + 1 <= B'Last,
          Post => U16_Of'Result =
                    (Shift_Left (Unsigned_16 (B (Off)), 8)
                     or Unsigned_16 (B (Off + 1)));

   --  Big-endian U32 combination of four bytes.
   function U32_Of (B : Byte_Array; Off : Byte_Index) return Unsigned_32
     with Pre  => Off >= B'First and Off + 3 <= B'Last,
          Post => U32_Of'Result =
                    (Shift_Left (Unsigned_32 (B (Off)), 24)
                     or Shift_Left (Unsigned_32 (B (Off + 1)), 16)
                     or Shift_Left (Unsigned_32 (B (Off + 2)), 8)
                     or Unsigned_32 (B (Off + 3)));

   --  Big-endian store of U16 into two bytes; the other bytes are untouched.
   procedure Put_U16 (B : in out Byte_Array; Off : Byte_Index; V : Unsigned_16)
     with Pre  => Off >= B'First and Off + 1 <= B'Last,
          Post => B (Off) = Unsigned_8 (Shift_Right (V, 8) and 16#FF#)
                   and B (Off + 1) = Unsigned_8 (V and 16#FF#)
                   and (for all I in Byte_Index =>
                          (if I /= Off and I /= Off + 1 then B (I) = B'Old (I)));

   --  Big-endian store of U32 into four bytes; the other bytes are untouched.
   procedure Put_U32 (B : in out Byte_Array; Off : Byte_Index; V : Unsigned_32)
     with Pre  => Off >= B'First and Off + 3 <= B'Last,
          Post => B (Off)     = Unsigned_8 (Shift_Right (V, 24) and 16#FF#)
                   and B (Off + 1) = Unsigned_8 (Shift_Right (V, 16) and 16#FF#)
                   and B (Off + 2) = Unsigned_8 (Shift_Right (V, 8) and 16#FF#)
                   and B (Off + 3) = Unsigned_8 (V and 16#FF#)
                   and (for all I in Byte_Index =>
                          (if I /= Off and I /= Off + 1
                             and I /= Off + 2 and I /= Off + 3
                           then B (I) = B'Old (I)));

end Schild_Net_Bytes;
