-- Copyright (C) 2026 Aleksandr Irganov
-- SPDX-License-Identifier: GPL-2.0-only
--
-- Schild TCB — ML-KEM coefficient compression (FIPS 203 / Kyber, d_u = 10).
-- Compresses 256 coefficients (mod 3329) into 128 bytes (4 bits each) and
-- decompresses back.  Proved at SPARK Level 4 (modular 32-bit arithmetic,
-- fixed shifts, bounded loops).  Conformance via the ML-KEM KAT.

with Schild_Mlkem_Ntt_Reduce; use Schild_Mlkem_Ntt_Reduce;
with Schild_Mlkem_Ntt;
with Schild_Shake;
with Interfaces;              use Interfaces;

package Schild_Mlkem_Compress
  with SPARK_Mode => On
is
   subtype U32 is Unsigned_32;
   subtype U8  is Unsigned_8;

   --  A degree-255 polynomial (same shape as Schild_Mlkem_Ntt.Poly).
   subtype Poly is Schild_Mlkem_Ntt.Poly;

   --  Compressed form: 4 bits per coefficient, 128 bytes.
   subtype Buf_128 is Schild_Shake.Byte_Array (0 .. 127);

   --  Compress: map each coefficient to {0, q/16, 2q/16, ..., 15q/16}.
   procedure Compress_Poly (R : out Buf_128; A : Poly);

   --  Decompress (approximate inverse).
   procedure Decompress_Poly (R : out Poly; A : Buf_128);

end Schild_Mlkem_Compress;
