-- Copyright (C) 2026 Aleksandr Irganov
-- SPDX-License-Identifier: GPL-2.0-only
--
-- Schild TCB — ML-KEM message <-> polynomial (FIPS 203 / Kyber poly.c).
-- Encodes a 32-byte message as a degree-255 polynomial (each bit -> 0 or
-- (Q+1)/2) and decodes back by rounding.  Proved at SPARK Level 4.

with Schild_Mlkem_Ntt; use Schild_Mlkem_Ntt;
with Schild_Shake;
with Interfaces;       use Interfaces;

package Schild_Mlkem_Msg
  with SPARK_Mode => On
is
   subtype U8 is Unsigned_8;

   --  32-byte message (ML-KEM-768: INDCPA message = 32 bytes).
   subtype Msg_32 is Schild_Shake.Byte_Array (0 .. 31);

   --  Encode Msg into a polynomial: bit j of byte i -> coeff (Q+1)/2 or 0.
   procedure Poly_Frommsg (R : out Poly; Msg : Msg_32);

   --  Decode A back to a message by rounding each coefficient to the nearest
   --  of 0 or (Q+1)/2.
   procedure Poly_Tomsg (R : out Msg_32; A : Poly);

end Schild_Mlkem_Msg;
