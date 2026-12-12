-- Copyright (C) 2026 Aleksandr Irganov
-- SPDX-License-Identifier: GPL-2.0-only
--
-- Schild TCB — ML-KEM centered-binomial noise sampling (FIPS 203 / Kyber).
-- Turns uniformly random bytes (from SHAKE) into a polynomial whose
-- coefficients follow a centered binomial distribution of parameter eta=2 or
-- eta=3.  Proved at SPARK Level 4 (modular 32-bit bit manipulation, bounded
-- loops, constrained buffers).  Conformance via the ML-KEM KAT.

with Schild_Mlkem_Ntt_Reduce; use Schild_Mlkem_Ntt_Reduce;
with Schild_Mlkem_Ntt;
with Schild_Shake;
with Interfaces;              use Interfaces;

package Schild_Mlkem_Cbd
  with SPARK_Mode => On
is
   subtype U32 is Unsigned_32;
   subtype U8  is Unsigned_8;

   --  A degree-255 polynomial (same shape as Schild_Mlkem_Ntt.Poly).
   subtype Poly is Schild_Mlkem_Ntt.Poly;

   --  eta=2 input: 2 * 256 / 4 = 128 bytes.
   subtype Buf_Eta2 is Schild_Shake.Byte_Array (0 .. 127);

   --  eta=3 input: 3 * 256 / 4 = 192 bytes.
   subtype Buf_Eta3 is Schild_Shake.Byte_Array (0 .. 191);

   --  Centered binomial, eta=2 (ML-KEM-768/1024).
   procedure Poly_Cbd_Eta2 (R : out Poly; Buf : Buf_Eta2);

   --  Centered binomial, eta=3 (ML-KEM-512).
   procedure Poly_Cbd_Eta3 (R : out Poly; Buf : Buf_Eta3);

end Schild_Mlkem_Cbd;
