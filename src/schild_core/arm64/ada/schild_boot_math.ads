-- Copyright (C) 2026 Aleksandr Irganov
-- SPDX-License-Identifier: GPL-2.0-only

-- Loader arithmetic (host-side, x86 boot path; mirrors schild_sel4_loader.c
-- align_up / size_to_bits).  Pure arithmetic over Unsigned_64, so it lives in
-- the shared SPARK proof crate (arm64/ada) and the host loader can `with` it.
-- Requirement: BOOT-HLR-7 (loader arithmetic: align_up / size_to_bits).
--   BOOT-LLR-7.1: Align_Up (round up to a power-of-two alignment).
--   BOOT-LLR-7.2: Size_To_Bits (floor log2).
with Interfaces; use Interfaces;

package Schild_Boot_Math with SPARK_Mode => On is

   subtype Word is Unsigned_64;

   --  Pure helper: 2**K (K <= 63 so it fits in Word).  Non-ghost so it can be
   --  used both in contracts and in the executable body of Size_To_Bits.
   function Pow2 (K : Word) return Word is
     (if K = 0 then 1 else 2 * Pow2 (K - 1))
   with Pre => K <= 63, Subprogram_Variant => (Decreases => K);

   --  Round Addr up to the smallest multiple of Align that is >= Addr.
   --  Align must be a (non-zero) power of two, and Addr + Align - 1 must not
   --  wrap (so the result stays within Word).
   function Align_Up (Addr, Align : Word) return Word
   with Pre  => Align /= 0
                and (Align and (Align - 1)) = 0        -- Align is a power of two
                and Addr <= Word'Last - (Align - 1),   -- Addr + Align - 1 no wrap
        Post => Align_Up'Result >= Addr
                and Align_Up'Result mod Align = 0
                and Align_Up'Result - Addr < Align;

   --  floor(log2(Size)): for Size >= 1 the unique Result <= 63 with
   --  2**Result <= Size < 2**(Result+1) (the upper bound is implied by
   --  Result = 63, since 2**64 does not fit in Word); Size = 0 -> Result = 0.
   function Size_To_Bits (Size : Word) return Word
   with Post => Size_To_Bits'Result <= 63
                and (if Size = 0 then Size_To_Bits'Result = 0
                     else Pow2 (Size_To_Bits'Result) <= Size
                          and (if Size_To_Bits'Result < 63
                               then Size < Pow2 (Size_To_Bits'Result + 1)));

end Schild_Boot_Math;
