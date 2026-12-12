-- Copyright (C) 2026 Aleksandr Irganov
-- SPDX-License-Identifier: GPL-2.0-only
--
-- Schild TCB — ML-KEM rejection sampling (FIPS 203 / Kyber).  Turns a buffer
-- of uniformly random bytes into coefficients in 0 .. Q-1 by rejecting 12-bit
-- candidates >= Q.  Proved at SPARK Level 4 (bounded loop, modular bit
-- manipulation).  The retry-to-256 wrapper (Poly_Uniform) is a trusted seam
-- validated by the ML-KEM KAT.

with Schild_Mlkem_Ntt_Reduce; use Schild_Mlkem_Ntt_Reduce;
with Schild_Mlkem_Ntt;
with Interfaces;              use Interfaces;

package Schild_Mlkem_Rej
  with SPARK_Mode => On
is
   subtype U32 is Unsigned_32;
   subtype U16 is Unsigned_16;
   subtype U8  is Unsigned_8;

   subtype Poly is Schild_Mlkem_Ntt.Poly;

   --  One SHAKE128 rate block: 168 bytes = 56 groups of 3 bytes.
   type Buf_Rate is array (0 .. 167) of U8;

   --  Rejection-sample Buf into R.  Each 3-byte group yields two 12-bit
   --  candidates; a candidate is accepted only when < 3329.  Count reports
   --  how many coefficients were written (R(0 .. Count-1)).
   procedure Rej_Uniform (Buf : Buf_Rate; R : out Poly; Count : out Natural);

end Schild_Mlkem_Rej;
