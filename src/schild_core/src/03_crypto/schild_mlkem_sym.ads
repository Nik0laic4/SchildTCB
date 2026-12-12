-- Copyright (C) 2026 Aleksandr Irganov
-- SPDX-License-Identifier: GPL-2.0-only
--
-- Schild TCB — ML-KEM symmetric primitives (FIPS 203 §4.1).
-- PRF = SHAKE256(key || nonce); XOF = SHAKE128(seed || x || y).  Proved at
-- SPARK Level 4 (thin wrappers over the proved Schild_Shake sponge).

with Schild_Shake; use Schild_Shake;
with Interfaces;   use Interfaces;

package Schild_Mlkem_Sym
  with SPARK_Mode => On
is
   subtype U8 is Unsigned_8;

   --  32-byte seed (FIPS 203 §4.1: d = 32 for the standard parameter sets).
   subtype Seed_32 is Byte_Array (0 .. 31);

   --  PRF: SHAKE256(key || nonce), writes Output'Length bytes.
   procedure PRF (Key : Seed_32; Nonce : U8; Output : out Byte_Array);

   --  XOF: SHAKE128(seed || x || y), writes Output'Length bytes.
   procedure XOF (Seed : Seed_32; X, Y : U8; Output : out Byte_Array);

end Schild_Mlkem_Sym;
