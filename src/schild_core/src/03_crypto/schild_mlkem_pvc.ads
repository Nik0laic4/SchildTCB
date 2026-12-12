-- Copyright (C) 2026 Aleksandr Irganov
-- SPDX-License-Identifier: GPL-2.0-only
--
-- Schild TCB — ML-KEM polynomial-vector (de)serialization and (de)compression
-- (FIPS 203 / Kyber polyvec.c).  tobytes/frombytes use 12-bit packing (384
-- bytes per polynomial); compress/decompress use 10-bit packing (320 bytes
-- per polynomial, d_u = 10).  Proved at SPARK Level 4.

with Schild_Mlkem_Ntt; use Schild_Mlkem_Ntt;
with Schild_Mlkem_Ser; use Schild_Mlkem_Ser;
with Schild_Mlkem_Pv;   use Schild_Mlkem_Pv;
with Schild_Shake;
with Schild_Mlkem_Ntt_Reduce; use Schild_Mlkem_Ntt_Reduce;
with Interfaces;              use Interfaces;

package Schild_Mlkem_Pvc
  with SPARK_Mode => On
is
   subtype U8  is Unsigned_8;
   subtype U16 is Unsigned_16;
   subtype U32 is Unsigned_32;
   subtype U64 is Unsigned_64;

   K : constant := 3;  --  ML-KEM-768

   subtype Polyvec is Schild_Mlkem_Pv.Polyvec;

   --  12-bit serialized form: K * 384 bytes.
   subtype Buf_1152 is Schild_Shake.Byte_Array (0 .. K * 384 - 1);

   --  10-bit compressed form: K * 320 bytes.
   subtype Buf_960 is Schild_Shake.Byte_Array (0 .. K * 320 - 1);

   procedure Polyvec_Tobytes (R : out Buf_1152; V : Polyvec);
   procedure Polyvec_Frombytes (V : out Polyvec; A : Buf_1152);
   procedure Polyvec_Compress (R : out Buf_960; V : Polyvec);
   procedure Polyvec_Decompress (V : out Polyvec; A : Buf_960);

end Schild_Mlkem_Pvc;
