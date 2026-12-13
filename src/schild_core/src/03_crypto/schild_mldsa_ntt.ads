-- Copyright (C) 2026 Aleksandr Irganov
-- SPDX-License-Identifier: GPL-2.0-only
--
-- Schild TCB -- ML-DSA number-theoretic transform (FIPS 204 / Dilithium).
-- The NTT loop bodies are a trusted seam (Off), validated by the ML-DSA KAT;
-- the coefficient arithmetic they call lives in Schild_Mldsa_Reduce.

with Interfaces; use Interfaces;

package Schild_Mldsa_Ntt
  with SPARK_Mode => On
is
   type Poly is array (0 .. 255) of Integer_32;

   procedure Ntt (P : in out Poly);             --  trusted seam
   procedure Invntt_Tomont (P : in out Poly);   --  trusted seam

   --  Pointwise Montgomery multiply (C = A .* B * 2^-32).  Trusted seam.
   procedure Poly_Pointwise_Montgomery (C : out Poly; A, B : Poly);

end Schild_Mldsa_Ntt;
