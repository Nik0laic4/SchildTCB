-- Copyright (C) 2026 Aleksandr Irganov
-- SPDX-License-Identifier: GPL-2.0-only
--
-- Schild TCB — ML-DSA polynomial (de)serialization (FIPS 204 / Dilithium
-- packing.c, poly-level).  Proved at SPARK Level 4.  ML-DSA-65: ETA=4,
-- GAMMA1=2^19, GAMMA2=(Q-1)/32.

with Interfaces;        use Interfaces;
with Schild_Shake;
with Schild_Mldsa_Ntt;

package Schild_Mldsa_Pack
  with SPARK_Mode => On
is
   use Schild_Mldsa_Ntt;

   ETA    : constant Integer_32 := 4;
   GAMMA1 : constant Integer_32 := 2**19;             --  524288
   GAMMA2 : constant Integer_32 := (8380417 - 1) / 32;  --  261888

   subtype Buf_Eta is Schild_Shake.Byte_Array (0 .. 127);   --  POLYETA (ETA=4)
   subtype Buf_T1  is Schild_Shake.Byte_Array (0 .. 319);   --  POLYT1
   subtype Buf_T0  is Schild_Shake.Byte_Array (0 .. 415);   --  POLYT0
   subtype Buf_Z   is Schild_Shake.Byte_Array (0 .. 639);   --  POLYZ (GAMMA1=2^19)
   subtype Buf_W1  is Schild_Shake.Byte_Array (0 .. 127);   --  POLYW1

   procedure Polyeta_Pack (R : out Buf_Eta; A : Poly)
     with Pre => (for all I in 0 .. 255 => A (I) in -ETA .. ETA);
   procedure Polyeta_Unpack (R : out Poly; A : Buf_Eta);

   procedure Polyt1_Pack (R : out Buf_T1; A : Poly)
     with Pre => (for all I in 0 .. 255 => A (I) in 0 .. 1023);
   procedure Polyt1_Unpack (R : out Poly; A : Buf_T1);

   procedure Polyt0_Pack (R : out Buf_T0; A : Poly)
     with Pre => (for all I in 0 .. 255 => A (I) in -4095 .. 4096);
   procedure Polyt0_Unpack (R : out Poly; A : Buf_T0);

   procedure Polyz_Pack (R : out Buf_Z; A : Poly)
     with Pre => (for all I in 0 .. 255 => A (I) in -(GAMMA1 - 1) .. GAMMA1);
   procedure Polyz_Unpack (R : out Poly; A : Buf_Z);

   procedure Polyw1_Pack (R : out Buf_W1; A : Poly)
     with Pre => (for all I in 0 .. 255 => A (I) in 0 .. 15);

end Schild_Mldsa_Pack;
