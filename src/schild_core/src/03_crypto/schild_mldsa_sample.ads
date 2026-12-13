-- Copyright (C) 2026 Aleksandr Irganov
-- SPDX-License-Identifier: GPL-2.0-only
--
-- Schild TCB — ML-DSA sampling (FIPS 204 / Dilithium poly.c).  Rejection
-- sampling + SHAKE XOF streams; the retry loops are a trusted seam (Off),
-- validated by the ML-DSA KAT.

with Interfaces;   use Interfaces;
with Schild_Shake;
with Schild_Mldsa_Ntt;
with Schild_Mldsa_Pack;

package Schild_Mldsa_Sample
  with SPARK_Mode => On
is
   use Schild_Mldsa_Ntt;

   subtype Seed_32 is Schild_Shake.Byte_Array (0 .. 31);
   subtype Seed_48 is Schild_Shake.Byte_Array (0 .. 47);   --  CTILDEBYTES
   subtype Seed_64 is Schild_Shake.Byte_Array (0 .. 63);

   TAU    : constant := 49;
   GAMMA1 : constant Integer_32 := 2**19;

   procedure Poly_Uniform (A : out Poly; Seed : Seed_32; Nonce : Unsigned_16);
   procedure Poly_Uniform_Eta (A : out Poly; Seed : Seed_64; Nonce : Unsigned_16);
   procedure Poly_Uniform_Gamma1 (A : out Poly; Seed : Seed_64; Nonce : Unsigned_16);
   procedure Poly_Challenge (C : out Poly; Seed : Seed_48);

end Schild_Mldsa_Sample;
