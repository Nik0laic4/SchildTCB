-- Copyright (C) 2026 Aleksandr Irganov
-- SPDX-License-Identifier: GPL-2.0-only

pragma Spark_Mode (Off);  --  trusted seam: composes Off NTT + rejection retry

with Interfaces;
with Schild_Mlkem_Compress;
with Schild_Mlkem_Noise;
with Schild_Mlkem_Ntt;    use Schild_Mlkem_Ntt;
with Schild_Mlkem_Poly;   use Schild_Mlkem_Poly;
with Schild_Mlkem_Pv;

package body Schild_Mlkem_Indcpa is

   --  Static matrix buffer (9 KB, K x K polynomials): re-derived from rho/seed2
   --  on every Keypair/Enc, so it stays out of the per-call stack frame.
   --  Single-threaded use (the TCB crypto is not reentrant).
   A_Buf : Schild_Mlkem_Pv.Matrix;

   --  Static polynomial-vector / polynomial workspace (single-threaded; shared
   --  by Indcpa_Keypair/Enc/Dec).  Keeps the large Polyvec/Poly working buffers
   --  out of the per-call stack frame.
   Wk_V : array (1 .. 4) of Schild_Mlkem_Pv.Polyvec;  -- S/Sp/Bvec(1) E/Ep/Skpv(2) T/Bvec(3) Pkpv(4)
   Wk_P : array (1 .. 3) of Schild_Mlkem_Ntt.Poly;    -- Tmp/V(1) Kpoly/Mp(2) Epp(3)

   --  hash_g(coins || K) = SHA3-512 -> rho || sigma.
   procedure Hash_G (Coins : Schild_Mlkem_Sym.Seed_32;
                     Rho, Sigma : out Schild_Mlkem_Sym.Seed_32)
   is
      Buf : Schild_Shake.Byte_Array (0 .. 32) := [others => 0];
      D   : Schild_Shake.Digest_64;
   begin
      Buf (0 .. 31) := Coins;
      Buf (32) := Unsigned_8 (Schild_Mlkem_Pv.K);
      D := Schild_Shake.SHA3_512 (Buf);
      Rho := D (0 .. 31);
      Sigma := D (32 .. 63);
   end Hash_G;

   procedure Indcpa_Keypair (Pk : out Buf_1184; Sk : out Schild_Mlkem_Pvc.Buf_1152;
                             Coins : Schild_Mlkem_Sym.Seed_32)
   is
      Rho, Sigma : Schild_Mlkem_Sym.Seed_32;
      S   : Schild_Mlkem_Pv.Polyvec renames Wk_V(1);
      E   : Schild_Mlkem_Pv.Polyvec renames Wk_V(2);
      T   : Schild_Mlkem_Pv.Polyvec renames Wk_V(3);
      Tmp : Schild_Mlkem_Ntt.Poly renames Wk_P(1);
      B : Schild_Mlkem_Pvc.Buf_1152;
   begin
      Hash_G (Coins, Rho, Sigma);
      Schild_Mlkem_Pv.Gen_Matrix (A_Buf, Rho);

      for I in 0 .. Schild_Mlkem_Pv.K - 1 loop
         Schild_Mlkem_Noise.Poly_Getnoise_Eta2 (S (I), Sigma, Unsigned_8 (I));
      end loop;
      for I in 0 .. Schild_Mlkem_Pv.K - 1 loop
         Schild_Mlkem_Noise.Poly_Getnoise_Eta2 (E (I), Sigma, Unsigned_8 (Schild_Mlkem_Pv.K + I));
      end loop;

      Schild_Mlkem_Pv.Polyvec_Ntt (S);
      Schild_Mlkem_Pv.Polyvec_Ntt (E);

      for I in 0 .. Schild_Mlkem_Pv.K - 1 loop
         Schild_Mlkem_Pv.Polyvec_Basemul_Acc (Tmp, A_Buf (I), S);
         Poly_Tomont (Tmp);
         T (I) := Tmp;
      end loop;

      Schild_Mlkem_Pv.Polyvec_Add (T, T, E);
      Schild_Mlkem_Pv.Polyvec_Reduce (T);

      Schild_Mlkem_Pvc.Polyvec_Tobytes (B, S);
      Sk := B;
      Schild_Mlkem_Pvc.Polyvec_Tobytes (B, T);
      Pk (0 .. 1151) := B;
      Pk (1152 .. 1183) := Rho;
   end Indcpa_Keypair;

   procedure Indcpa_Enc (C : out Buf_1088; M : Schild_Mlkem_Msg.Msg_32;
                         Pk : Buf_1184; Coins : Schild_Mlkem_Sym.Seed_32)
   is
      Seed2 : Schild_Mlkem_Sym.Seed_32;
      Sp   : Schild_Mlkem_Pv.Polyvec renames Wk_V(1);
      Ep   : Schild_Mlkem_Pv.Polyvec renames Wk_V(2);
      Bvec : Schild_Mlkem_Pv.Polyvec renames Wk_V(3);
      Pkpv : Schild_Mlkem_Pv.Polyvec renames Wk_V(4);
      V     : Schild_Mlkem_Ntt.Poly renames Wk_P(1);
      Kpoly : Schild_Mlkem_Ntt.Poly renames Wk_P(2);
      Epp   : Schild_Mlkem_Ntt.Poly renames Wk_P(3);
      Bufv : Schild_Mlkem_Pvc.Buf_1152;
      Bufc : Schild_Mlkem_Pvc.Buf_960;
      Bufp : Schild_Mlkem_Compress.Buf_128;
   begin
      Bufv := Pk (0 .. 1151);
      Schild_Mlkem_Pvc.Polyvec_Frombytes (Pkpv, Bufv);
      Seed2 := Pk (1152 .. 1183);

      Schild_Mlkem_Msg.Poly_Frommsg (Kpoly, M);
      Schild_Mlkem_Pv.Gen_Matrix (A_Buf, Seed2, Transposed => True);   --  gen_at

      for I in 0 .. Schild_Mlkem_Pv.K - 1 loop
         Schild_Mlkem_Noise.Poly_Getnoise_Eta2 (Sp (I), Coins, Unsigned_8 (I));
      end loop;
      for I in 0 .. Schild_Mlkem_Pv.K - 1 loop
         Schild_Mlkem_Noise.Poly_Getnoise_Eta2 (Ep (I), Coins, Unsigned_8 (Schild_Mlkem_Pv.K + I));
      end loop;
      Schild_Mlkem_Noise.Poly_Getnoise_Eta2 (Epp, Coins, Unsigned_8 (2 * Schild_Mlkem_Pv.K));

      Schild_Mlkem_Pv.Polyvec_Ntt (Sp);

      for I in 0 .. Schild_Mlkem_Pv.K - 1 loop
         Schild_Mlkem_Pv.Polyvec_Basemul_Acc (Bvec (I), A_Buf (I), Sp);
      end loop;
      Schild_Mlkem_Pv.Polyvec_Basemul_Acc (V, Pkpv, Sp);

      Schild_Mlkem_Pv.Polyvec_Invntt_Tomont (Bvec);
      Poly_Invntt_Tomont (V);

      Schild_Mlkem_Pv.Polyvec_Add (Bvec, Bvec, Ep);
      Poly_Add (V, V, Epp);
      Poly_Add (V, V, Kpoly);
      Schild_Mlkem_Pv.Polyvec_Reduce (Bvec);
      Poly_Reduce (V);

      Schild_Mlkem_Pvc.Polyvec_Compress (Bufc, Bvec);
      Schild_Mlkem_Compress.Compress_Poly (Bufp, V);
      C (0 .. 959) := Bufc;
      C (960 .. 1087) := Bufp;
   end Indcpa_Enc;

   procedure Indcpa_Dec (M : out Schild_Mlkem_Msg.Msg_32; C : Buf_1088;
                         Sk : Schild_Mlkem_Pvc.Buf_1152)
   is
      Bvec : Schild_Mlkem_Pv.Polyvec renames Wk_V(1);
      Skpv : Schild_Mlkem_Pv.Polyvec renames Wk_V(2);
      V    : Schild_Mlkem_Ntt.Poly renames Wk_P(1);
      Mp   : Schild_Mlkem_Ntt.Poly renames Wk_P(2);
      Bufc : Schild_Mlkem_Pvc.Buf_960;
      Bufp : Schild_Mlkem_Compress.Buf_128;
   begin
      Bufc := C (0 .. 959);
      Bufp := C (960 .. 1087);
      Schild_Mlkem_Pvc.Polyvec_Decompress (Bvec, Bufc);
      Schild_Mlkem_Compress.Decompress_Poly (V, Bufp);
      Schild_Mlkem_Pvc.Polyvec_Frombytes (Skpv, Sk);

      Schild_Mlkem_Pv.Polyvec_Ntt (Bvec);
      Schild_Mlkem_Pv.Polyvec_Basemul_Acc (Mp, Skpv, Bvec);
      Poly_Invntt_Tomont (Mp);

      Poly_Sub (Mp, V, Mp);
      Poly_Reduce (Mp);

      Schild_Mlkem_Msg.Poly_Tomsg (M, Mp);
   end Indcpa_Dec;

end Schild_Mlkem_Indcpa;
