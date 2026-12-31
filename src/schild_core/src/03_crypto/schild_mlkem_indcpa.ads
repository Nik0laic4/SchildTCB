-- Copyright (C) 2026 Aleksandr Irganov
-- SPDX-License-Identifier: GPL-2.0-only
--
-- Schild TCB — ML-KEM INDCPA core (FIPS 203 §3 / Kyber indcpa.c).
-- KeyGen, Enc, Dec for the underlying PKE.  The body is a trusted seam
-- (composes the Off NTT / rejection retry); conformance via the ML-KEM KAT.

with Schild_Mlkem_Sym;  use Schild_Mlkem_Sym;
with Schild_Mlkem_Pv;   use Schild_Mlkem_Pv;
with Schild_Mlkem_Pvc;  use Schild_Mlkem_Pvc;
with Schild_Mlkem_Ser;  use Schild_Mlkem_Ser;
with Schild_Mlkem_Msg;  use Schild_Mlkem_Msg;
with Schild_Mlkem_Compress; use Schild_Mlkem_Compress;
with Schild_Mlkem_Noise; use Schild_Mlkem_Noise;
with Schild_Shake;
with Interfaces;       use Interfaces;

package Schild_Mlkem_Indcpa
  with SPARK_Mode => On
is
   subtype U8 is Unsigned_8;

   --  ML-KEM-768 sizes: pk = K*384 + 32, sk = K*384, ct = K*320 + 128.
   subtype Buf_1184 is Schild_Shake.Byte_Array (0 .. 1183);
   subtype Buf_1088 is Schild_Shake.Byte_Array (0 .. 1087);

   --  Reentrancy: the body keeps the A-matrix and the polynomial working set
   --  in package-level static buffers (A_Buf, Wk_V/Wk_P). The TCB crypto is
   --  single-threaded, so Indcpa_Keypair / Indcpa_Enc / Indcpa_Dec are NOT
   --  reentrant and must not be called concurrently.

   procedure Indcpa_Keypair (Pk : out Buf_1184; Sk : out Buf_1152; Coins : Seed_32);
   procedure Indcpa_Enc (C : out Buf_1088; M : Msg_32; Pk : Buf_1184; Coins : Seed_32);
   procedure Indcpa_Dec (M : out Msg_32; C : Buf_1088; Sk : Buf_1152);

end Schild_Mlkem_Indcpa;
