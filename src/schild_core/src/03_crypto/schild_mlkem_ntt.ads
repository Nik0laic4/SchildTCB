-- Copyright (C) 2026 Aleksandr Irganov
-- SPDX-License-Identifier: GPL-2.0-only
--
-- Schild TCB — ML-KEM number-theoretic transform over Z_q[X]/(X^256+1),
-- q = 3329 (FIPS 203 / Kyber).  The modular reductions are proved at SPARK
-- Level 4 in Schild_Mlkem_Ntt_Reduce; the NTT loop bodies here are a trusted
-- seam (the nested-butterfly coefficient bounds are beyond the SMT provers),
-- validated by the ML-KEM known-answer tests.  Spec is SPARK_Mode On.

with Schild_Mlkem_Ntt_Reduce; use Schild_Mlkem_Ntt_Reduce;

package Schild_Mlkem_Ntt
  with SPARK_Mode => On
is
   subtype Coeff is Schild_Mlkem_Ntt_Reduce.Coeff;

   --  A degree-255 polynomial.
   type Poly is array (0 .. 255) of Coeff;

   --  Forward NTT (incomplete, bit-reversed output).
   procedure Ntt (P : in out Poly);

   --  Inverse NTT and conversion to Montgomery (FIPS 203 / Kyber invntt_tomont).
   procedure Invntt (P : in out Poly);

   --  Pointwise NTT-domain basemul of two degree-1 pairs (FIPS 203).
   procedure Basemul
     (R0, R1 : out Coeff;
      A0, A1 : Coeff;
      B0, B1 : Coeff;
      Zeta   : Coeff);

   --  poly_ntt: forward NTT + Barrett reduction (Kyber poly_ntt).
   procedure Poly_Ntt (P : in out Poly);

   --  poly_invntt_tomont (Kyber poly_invntt_tomont).
   procedure Poly_Invntt_Tomont (P : in out Poly);

   --  Full multiplication: invntt(basemul(ntt(a), ntt(b))) = a * b in R_q.
   procedure Poly_Mul (R : out Poly; A, B : Poly);

   --  Raw NTT-domain basemul: R = A ∘ B pointwise (inputs already NTT'd).
   --  No inverse transform — used by the matrix-vector product.
   procedure Poly_Basemul (R : out Poly; A, B : Poly);

end Schild_Mlkem_Ntt;
