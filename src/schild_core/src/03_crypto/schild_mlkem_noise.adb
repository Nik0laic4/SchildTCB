-- Copyright (C) 2026 Aleksandr Irganov
-- SPDX-License-Identifier: GPL-2.0-only

pragma Spark_Mode (On);

with Schild_Mlkem_Sym; use Schild_Mlkem_Sym;
with Schild_Mlkem_Cbd; use Schild_Mlkem_Cbd;
with Schild_Mlkem_Ntt;

package body Schild_Mlkem_Noise is

   procedure Poly_Getnoise_Eta2
     (R : out Schild_Mlkem_Ntt.Poly; Seed : Seed_32; Nonce : U8)
   is
      Buf : Buf_Eta2;  --  128 bytes (eta = 2)
   begin
      PRF (Seed, Nonce, Buf);
      Poly_Cbd_Eta2 (R, Buf);
   end Poly_Getnoise_Eta2;

end Schild_Mlkem_Noise;
