-- Copyright (C) 2026 Aleksandr Irganov
-- SPDX-License-Identifier: GPL-2.0-only

pragma Spark_Mode (Off);  --  trusted seam: FO transform over the INDCPA core

with Interfaces;         use Interfaces;
with Schild_Mlkem_Pvc;
with Schild_Mlkem_Msg;

package body Schild_Mlkem_Kem is

   procedure Kem_Keypair (Pk : out Buf_1184; Sk : out Buf_2400; Coins : Buf_64) is
      H : Schild_Shake.Digest_32;
      Dkpke : Schild_Mlkem_Pvc.Buf_1152;
   begin
      --  (ek, dk_pke) = K-PKE.KeyGen(d)
      Indcpa_Keypair (Pk, Dkpke, Coins (0 .. 31));
      Sk (0 .. 1151) := Dkpke;
      Sk (1152 .. 2335) := Pk;                --  append ek
      H := SHA3_256 (Pk);                     --  H(ek)
      Sk (2336 .. 2367) := H;
      Sk (2368 .. 2399) := Coins (32 .. 63);  --  z
   end Kem_Keypair;

   procedure Kem_Encaps (Ct : out Buf_1088; Ss : out Seed_32; Pk : Buf_1184; M : Seed_32) is
      Buf : Schild_Shake.Byte_Array (0 .. 63);
      Kr  : Schild_Shake.Digest_64;
      Msg : Schild_Mlkem_Msg.Msg_32;
   begin
      Buf (0 .. 31) := M;                 --  m (the random message, FIPS 203 Alg. 17)
      Buf (32 .. 63) := SHA3_256 (Pk);     --  H(ek)
      Kr := SHA3_512 (Buf);                --  G(m || H(ek))
      Msg := Buf (0 .. 31);
      Indcpa_Enc (Ct, Msg, Pk, Kr (32 .. 63));  --  c = Enc(ek, m, r)
      Ss := Kr (0 .. 31);                  --  K
   end Kem_Encaps;

   procedure Kem_Decaps (Ss : out Seed_32; Ct : Buf_1088; Sk : Buf_2400) is
      Buf : Schild_Shake.Byte_Array (0 .. 63);
      Kr  : Schild_Shake.Digest_64;
      Cmp : Buf_1088;
      Pk  : Buf_1184;
      Z   : Seed_32;
      M   : Schild_Mlkem_Msg.Msg_32;
      Fail : Boolean;
      Zc  : Schild_Shake.Byte_Array (0 .. 1119);
   begin
      Pk := Sk (1152 .. 2335);
      Z  := Sk (2368 .. 2399);
      Indcpa_Dec (M, Ct, Sk (0 .. 1151));  --  m' = Dec(dk_pke, c)
      Buf (0 .. 31) := M;
      Buf (32 .. 63) := Sk (2336 .. 2367);  --  H(ek)
      Kr := SHA3_512 (Buf);                --  G(m' || H(ek))
      Indcpa_Enc (Cmp, M, Pk, Kr (32 .. 63));  --  c' = Enc(ek, m', r')
      Fail := Ct /= Cmp;
      if Fail then
         Zc (0 .. 31) := Z;
         Zc (32 .. 1119) := Ct;
         Ss := (others => 0);
         SHAKE256 (Zc, Ss);                --  J(z || c)
      else
         Ss := Kr (0 .. 31);
      end if;
   end Kem_Decaps;

end Schild_Mlkem_Kem;
