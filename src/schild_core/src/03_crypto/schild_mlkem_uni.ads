-- Copyright (C) 2026 Aleksandr Irganov
-- SPDX-License-Identifier: GPL-2.0-only
--
-- Schild TCB — ML-KEM uniform polynomial sampling (FIPS 203 / Kyber
-- poly_uniform).  Generates a degree-255 polynomial with coefficients uniform
-- in 0 .. Q-1 from a 32-byte seed: SHAKE128 the seed, then rejection-sample
-- the rate blocks until 256 coefficients are filled.  The retry loop is a
-- trusted seam (body SPARK_Mode Off); conformance via the ML-KEM KAT.

with Schild_Mlkem_Sym; use Schild_Mlkem_Sym;
with Schild_Shake;     use Schild_Shake;
with Schild_Mlkem_Rej; use Schild_Mlkem_Rej;
with Schild_Mlkem_Ntt_Reduce; use Schild_Mlkem_Ntt_Reduce;
with Schild_Mlkem_Ntt;

package Schild_Mlkem_Uni
  with SPARK_Mode => On
is
   subtype Poly is Schild_Mlkem_Ntt.Poly;

   --  Rejection-sampled uniform polynomial from Seed (trusted seam + KAT).
   procedure Poly_Uniform (Seed : Seed_32; R : out Poly);

end Schild_Mlkem_Uni;
