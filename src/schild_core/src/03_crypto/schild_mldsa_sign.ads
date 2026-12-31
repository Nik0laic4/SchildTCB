-- Copyright (C) 2026 Aleksandr Irganov
-- SPDX-License-Identifier: GPL-2.0-only
--
-- Schild TCB — ML-DSA-65 KeyGen/Sign/Verify (FIPS 204 / Dilithium sign.c).
-- The FO/rejection composition is a trusted seam (Off), validated by the
-- ML-DSA KAT; it composes the proved arithmetic below.

with Interfaces;        use Interfaces;
with Schild_Shake;
with Schild_Mldsa_Ntt;
with Schild_Mldsa_Polyvec;

package Schild_Mldsa_Sign
  with SPARK_Mode => On
is
   use Schild_Mldsa_Ntt;
   use Schild_Mldsa_Polyvec;

   subtype Seed_32 is Schild_Shake.Byte_Array (0 .. 31);
   subtype Seed_64 is Schild_Shake.Byte_Array (0 .. 63);
   subtype Buf_Pk  is Schild_Shake.Byte_Array (0 .. 1951);
   subtype Buf_Sk  is Schild_Shake.Byte_Array (0 .. 4031);
   subtype Buf_Sig is Schild_Shake.Byte_Array (0 .. 3308);
   subtype Msg_33  is Schild_Shake.Byte_Array (0 .. 32);

   type Polyvecl_Matrix is array (0 .. K - 1) of Polyvecl;

   --  Reentrancy: the body keeps the A-matrix and the polynomial working set
   --  in package-level static buffers (Mat_Buf, Wk_K/Wk_L/Wk_P). The TCB crypto
   --  is single-threaded, so Mldsa_Keypair / Mldsa_Sign / Mldsa_Verify are NOT
   --  reentrant and must not be called concurrently.

   procedure Mldsa_Keypair (Pk : out Buf_Pk; Sk : out Buf_Sk; Seed : Seed_32);
   procedure Mldsa_Sign (Sig : out Buf_Sig; M : Msg_33; Sk : Buf_Sk;
                         Rnd : Seed_32 := [others => 0]);
   function Mldsa_Verify (Sig : Buf_Sig; M : Msg_33; Pk : Buf_Pk) return Boolean;

end Schild_Mldsa_Sign;
