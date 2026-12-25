-- Copyright (C) 2026 Aleksandr Irganov
-- SPDX-License-Identifier: GPL-2.0-only
--
-- Schild TCB — ML-KEM key encapsulation (FIPS 203 §3.4, Kyber kem.c).
-- KeyGen / Encaps / Decaps (the FO transform over the INDCPA core).  The body
-- is a trusted seam; conformance via the ML-KEM NIST KAT.
--
-- Side-channel note: this layer is proved for functional correctness and bounds
-- only — it is NOT claimed to be constant-time or masked.  Do not add masking or
-- constant-time countermeasures without measuring them on the target hardware
-- (compiler flags -O2/-O3 and the target platform change the behaviour); record
-- any such countermeasure as a trusted assumption, not a proof claim.  See the
-- HQC case: codeword masking against a replay attack made a power attack *more*
-- successful (secret-recovery probability ~10^-555 -> ~1.0).

with Schild_Mlkem_Indcpa; use Schild_Mlkem_Indcpa;
with Schild_Mlkem_Sym;    use Schild_Mlkem_Sym;
with Schild_Shake;        use Schild_Shake;
with Interfaces;          use Interfaces;

package Schild_Mlkem_Kem
  with SPARK_Mode => On
is
   subtype U8 is Unsigned_8;

   --  ML-KEM-768 sizes: dk = 2400 bytes, coins = 64 bytes (d || z).
   subtype Buf_2400 is Byte_Array (0 .. 2399);
   subtype Buf_64   is Byte_Array (0 .. 63);

   procedure Kem_Keypair (Pk : out Buf_1184; Sk : out Buf_2400; Coins : Buf_64);
   procedure Kem_Encaps (Ct : out Buf_1088; Ss : out Seed_32; Pk : Buf_1184; M : Seed_32);
   procedure Kem_Decaps (Ss : out Seed_32; Ct : Buf_1088; Sk : Buf_2400);

end Schild_Mlkem_Kem;
