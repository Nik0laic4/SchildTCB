-- Copyright (C) 2026 Aleksandr Irganov
-- SPDX-License-Identifier: GPL-2.0-only
--
-- Schild TCB — SHAKE128 / SHAKE256 / SHA3-256 sponge (FIPS 202).
--
-- Built on Schild_Keccak_1600.Permute.  Proved at SPARK Level 4 (no runtime
-- error): bounded loops, modular lane indexing, no dynamic memory.  Algorithmic
-- conformance is validated by the FIPS 202 known-answer vectors (see
-- tools/sel4/tests/shake_kat.adb).

with Schild_Keccak_1600; use Schild_Keccak_1600;
with Interfaces;         use Interfaces;

package Schild_Shake
  with SPARK_Mode => On
is
   subtype U8 is Unsigned_8;

   type Byte_Array is array (Natural range <>) of U8;

   --  SHAKE128 rate = 168 bytes (1344 bits); SHAKE256 / SHA3-256 = 136 bytes.
   Rate_128 : constant := 168;
   Rate_256 : constant := 136;

   --  SHA3-256 digest (32 bytes).
   subtype Digest_32 is Byte_Array (0 .. 31);

   --  SHA3-256 hash (FIPS 202 §6.1), 32-byte digest.
   function SHA3_256 (Data : Byte_Array) return Digest_32;

   --  SHA3-512 digest (64 bytes).
   subtype Digest_64 is Byte_Array (0 .. 63);

   --  SHA3-512 hash (FIPS 202 §6.1), 64-byte digest.
   function SHA3_512 (Data : Byte_Array) return Digest_64;

   --  SHAKE128 extendable-output function (FIPS 202 §6.2).  Writes
   --  Output'Length bytes.
   procedure SHAKE128 (Data : Byte_Array; Output : out Byte_Array);

   --  SHAKE256 extendable-output function (FIPS 202 §6.2).
   procedure SHAKE256 (Data : Byte_Array; Output : out Byte_Array);

private

   Max_Rate : constant := 168;  -- = Rate_128 (the larger rate)

   --  The sponge: absorb Data with pad10*1 (domain suffix), then squeeze
   --  Output'Length bytes.  Rate is bounded by Max_Rate so the rate-block
   --  indexing is provably in-bounds.
   procedure Sponge
     (Data    : Byte_Array;
      Rate    : Natural;
      Domain  : U8;
      Output  : out Byte_Array)
   with Pre => Rate in 1 .. Max_Rate;

end Schild_Shake;
