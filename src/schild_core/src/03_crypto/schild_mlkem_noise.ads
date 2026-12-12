-- Copyright (C) 2026 Aleksandr Irganov
-- SPDX-License-Identifier: GPL-2.0-only
--
-- Schild TCB — ML-KEM noise sampling (FIPS 203 / Kyber indcpa.c).
-- poly_getnoise_eta2 = centered-binomial(eta=2) of PRF(seed, nonce).
-- Proved at SPARK Level 4 (thin wrapper over proved PRF + CBD).

with Schild_Mlkem_Sym; use Schild_Mlkem_Sym;
with Schild_Mlkem_Ntt; use Schild_Mlkem_Ntt;
with Schild_Mlkem_Cbd;

package Schild_Mlkem_Noise
  with SPARK_Mode => On
is
   subtype U8 is Schild_Mlkem_Sym.U8;

   --  Sample a noise polynomial: eta=2 centered-binomial of PRF(seed, nonce).
   --  (ML-KEM-768: eta1 = eta2 = 2.)
   procedure Poly_Getnoise_Eta2 (R : out Poly; Seed : Seed_32; Nonce : U8);

end Schild_Mlkem_Noise;
