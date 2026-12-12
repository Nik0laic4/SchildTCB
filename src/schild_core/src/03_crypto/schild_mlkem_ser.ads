-- Copyright (C) 2026 Aleksandr Irganov
-- SPDX-License-Identifier: GPL-2.0-only
--
-- Schild TCB — ML-KEM polynomial serialization (FIPS 203 / Kyber poly.c).
-- Encodes a degree-255 polynomial as 384 bytes (12 bits per coefficient) and
-- decodes back.  Proved at SPARK Level 4 (bounded loops, fixed shifts).

with Schild_Mlkem_Ntt_Reduce; use Schild_Mlkem_Ntt_Reduce;
with Schild_Mlkem_Ntt;        use Schild_Mlkem_Ntt;
with Interfaces;              use Interfaces;

package Schild_Mlkem_Ser
  with SPARK_Mode => On
is
   subtype U8 is Unsigned_8;
   subtype U16 is Unsigned_16;

   --  Serialized form: 256 coefficients * 12 bits = 384 bytes.
   type Buf_384 is array (0 .. 383) of U8;

   --  Serialize A to 384 bytes (Kyber poly_tobytes).
   procedure Poly_Tobytes (R : out Buf_384; A : Poly);

   --  Deserialize A from 384 bytes (Kyber poly_frombytes).
   procedure Poly_Frombytes (R : out Poly; A : Buf_384);

end Schild_Mlkem_Ser;
