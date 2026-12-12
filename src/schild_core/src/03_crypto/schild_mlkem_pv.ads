-- Copyright (C) 2026 Aleksandr Irganov
-- SPDX-License-Identifier: GPL-2.0-only
--
-- Schild TCB — ML-KEM polynomial vector / matrix (FIPS 203 / Kyber polyvec.c).
-- Matrix generation (gen_matrix, gen_a) and vector add / forward-NTT.  The
-- body is a trusted seam (rejection-sampling retry + Off NTT); conformance via
-- the ML-KEM KAT.

with Schild_Mlkem_Sym; use Schild_Mlkem_Sym;
with Schild_Mlkem_Ntt; use Schild_Mlkem_Ntt;
with Schild_Mlkem_Poly;

package Schild_Mlkem_Pv
  with SPARK_Mode => On
is
   K : constant := 3;  --  ML-KEM-768 (K=3)

   type Polyvec is array (0 .. K - 1) of Poly;
   type Matrix  is array (0 .. K - 1) of Polyvec;

   --  Deterministically generate matrix A from Seed.  Transposed = False is
   --  gen_a (xof(seed, j, i)); True is gen_at (xof(seed, i, j)).
   procedure Gen_Matrix (A : out Matrix; Seed : Seed_32; Transposed : Boolean := False);

   --  R = X + Y (pointwise poly_add).
   procedure Polyvec_Add (R : out Polyvec; X, Y : Polyvec);

   --  Apply forward NTT to each polynomial.
   procedure Polyvec_Ntt (V : in out Polyvec);

   --  Apply inverse NTT + to-Montgomery to each polynomial.
   procedure Polyvec_Invntt_Tomont (V : in out Polyvec);

   --  Barrett-reduce each polynomial.
   procedure Polyvec_Reduce (V : in out Polyvec);

   --  Matrix-vector dot product in the NTT domain:
   --  R = sum(Basemul(A(I), B(I))), then Barrett-reduced.
   procedure Polyvec_Basemul_Acc (R : out Poly; A, B : Polyvec);

end Schild_Mlkem_Pv;
