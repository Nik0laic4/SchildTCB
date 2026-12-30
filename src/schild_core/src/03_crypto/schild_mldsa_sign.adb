-- Copyright (C) 2026 Aleksandr Irganov
-- SPDX-License-Identifier: GPL-2.0-only

pragma Spark_Mode (Off);  --  trusted seam: FO + rejection + hint composition

with Schild_Shake;
with Schild_Mldsa_Poly;
with Schild_Mldsa_Polyvec;
with Schild_Mldsa_Pack;
with Schild_Mldsa_Sample;
with Schild_Mldsa_Ntt;

package body Schild_Mldsa_Sign is

   use Schild_Mldsa_Polyvec;

   --  Static matrix buffer (30 KB): the ML-DSA-65 A matrix is re-derived from
   --  Rho on every Sign/Verify, so keeping it out of the per-call stack frame
   --  avoids a 57 KB Mldsa_Verify frame.  Single-threaded use: the TCB crypto
   --  is not reentrant.
   Mat_Buf : Polyvecl_Matrix;

   --  Static polynomial workspace (single-threaded; shared by Keypair/Sign/Verify).
   Wk_K : array (1 .. 6) of Polyveck;   -- S2(1) T1(2) T0(3) W1(4) W0(5) H(6)
   Wk_L : array (1 .. 4) of Polyvecl;   -- S1(1) S1hat(2) Y(3) Z(4)
   Wk_P : Poly;                          -- Cp

   BETA   : constant Integer_32 := 196;
   GAMMA1 : constant Integer_32 := 2**19;
   GAMMA2 : constant Integer_32 := 261_888;
   OMEGA  : constant := 55;

   subtype Buf_320 is Schild_Shake.Byte_Array (0 .. 319);
   subtype Buf_416 is Schild_Shake.Byte_Array (0 .. 415);
   subtype Buf_640 is Schild_Shake.Byte_Array (0 .. 639);
   subtype Buf_128 is Schild_Shake.Byte_Array (0 .. 127);

   procedure Matrix_Expand (Mat : out Polyvecl_Matrix; Rho : Seed_32) is
   begin
      for I in 0 .. K - 1 loop
         for J in 0 .. L - 1 loop
            Schild_Mldsa_Sample.Poly_Uniform
              (Mat (I) (J), Rho, Unsigned_16 (Shift_Left (Unsigned_16 (I), 8) + Unsigned_16 (J)));
         end loop;
      end loop;
   end Matrix_Expand;

   procedure Matrix_Pointwise (T : out Polyveck; Mat : Polyvecl_Matrix; V : Polyvecl) is
      Acc : Poly;
   begin
      for I in 0 .. K - 1 loop
         Schild_Mldsa_Ntt.Poly_Pointwise_Montgomery (Acc, Mat (I) (0), V (0));
         for J in 1 .. L - 1 loop
            declare
               P : Poly;
            begin
               Schild_Mldsa_Ntt.Poly_Pointwise_Montgomery (P, Mat (I) (J), V (J));
               Schild_Mldsa_Poly.Poly_Add (Acc, Acc, P);
            end;
         end loop;
         T (I) := Acc;
      end loop;
   end Matrix_Pointwise;

   --  Fused expand+pointwise: derive one matrix row (a Polyvecl) from Rho at a
   --  time and accumulate, so a function caller (Mldsa_Verify, which cannot use
   --  the package-level Mat_Buf) only needs a 5 KB row instead of the 30 KB
   --  full matrix on its stack.
   procedure Matrix_Pointwise_Expand (T : out Polyveck; Rho : Seed_32; V : Polyvecl) is
      Row : Polyvecl;
      Acc : Poly;
   begin
      for I in 0 .. K - 1 loop
         for J in 0 .. L - 1 loop
            Schild_Mldsa_Sample.Poly_Uniform
              (Row (J), Rho, Unsigned_16 (Shift_Left (Unsigned_16 (I), 8) + Unsigned_16 (J)));
         end loop;
         Schild_Mldsa_Ntt.Poly_Pointwise_Montgomery (Acc, Row (0), V (0));
         for J in 1 .. L - 1 loop
            declare
               P : Poly;
            begin
               Schild_Mldsa_Ntt.Poly_Pointwise_Montgomery (P, Row (J), V (J));
               Schild_Mldsa_Poly.Poly_Add (Acc, Acc, P);
            end;
         end loop;
         T (I) := Acc;
      end loop;
   end Matrix_Pointwise_Expand;

   procedure Polyvecl_Ntt (V : in out Polyvecl) is
   begin
      for I in 0 .. L - 1 loop
         Schild_Mldsa_Ntt.Ntt (V (I));
      end loop;
   end Polyvecl_Ntt;

   procedure Polyvecl_Invntt (V : in out Polyvecl) is
   begin
      for I in 0 .. L - 1 loop
         Schild_Mldsa_Ntt.Invntt_Tomont (V (I));
      end loop;
   end Polyvecl_Invntt;

   procedure Polyveck_Ntt (V : in out Polyveck) is
   begin
      for I in 0 .. K - 1 loop
         Schild_Mldsa_Ntt.Ntt (V (I));
      end loop;
   end Polyveck_Ntt;

   procedure Polyveck_Invntt (V : in out Polyveck) is
   begin
      for I in 0 .. K - 1 loop
         Schild_Mldsa_Ntt.Invntt_Tomont (V (I));
      end loop;
   end Polyveck_Invntt;

   procedure Pointwise_Poly_L (R : out Polyvecl; A : Poly; V : Polyvecl) is
   begin
      for I in 0 .. L - 1 loop
         Schild_Mldsa_Ntt.Poly_Pointwise_Montgomery (R (I), A, V (I));
      end loop;
   end Pointwise_Poly_L;

   procedure Pointwise_Poly_K (R : out Polyveck; A : Poly; V : Polyveck) is
   begin
      for I in 0 .. K - 1 loop
         Schild_Mldsa_Ntt.Poly_Pointwise_Montgomery (R (I), A, V (I));
      end loop;
   end Pointwise_Poly_K;

   procedure Uniform_Eta_L (V : out Polyvecl; Seed : Seed_64; Nonce : Unsigned_16) is
   begin
      for I in 0 .. L - 1 loop
         Schild_Mldsa_Sample.Poly_Uniform_Eta (V (I), Seed, Nonce + Unsigned_16 (I));
      end loop;
   end Uniform_Eta_L;

   procedure Uniform_Eta_K (V : out Polyveck; Seed : Seed_64; Nonce : Unsigned_16) is
   begin
      for I in 0 .. K - 1 loop
         Schild_Mldsa_Sample.Poly_Uniform_Eta (V (I), Seed, Nonce + Unsigned_16 (I));
      end loop;
   end Uniform_Eta_K;

   procedure Uniform_Gamma1_L (V : out Polyvecl; Seed : Seed_64; Nonce : Unsigned_16) is
   begin
      for I in 0 .. L - 1 loop
         Schild_Mldsa_Sample.Poly_Uniform_Gamma1
           (V (I), Seed, Unsigned_16 (L) * Nonce + Unsigned_16 (I));
      end loop;
   end Uniform_Gamma1_L;

   procedure Pack_Pk (Pk : out Buf_Pk; Rho : Seed_32; T1 : Polyveck) is
      B : Buf_320;
   begin
      for I in 0 .. 31 loop Pk (I) := Rho (I); end loop;
      for V in 0 .. K - 1 loop
         Schild_Mldsa_Pack.Polyt1_Pack (B, T1 (V));
         for I in 0 .. 319 loop Pk (32 + V * 320 + I) := B (I); end loop;
      end loop;
   end Pack_Pk;

   procedure Unpack_Pk (Rho : out Seed_32; T1 : out Polyveck; Pk : Buf_Pk) is
      B : Buf_320;
   begin
      for I in 0 .. 31 loop Rho (I) := Pk (I); end loop;
      for V in 0 .. K - 1 loop
         for I in 0 .. 319 loop B (I) := Pk (32 + V * 320 + I); end loop;
         Schild_Mldsa_Pack.Polyt1_Unpack (T1 (V), B);
      end loop;
   end Unpack_Pk;

   procedure Pack_Sk (Sk : out Buf_Sk; Rho, Key : Seed_32; Tr : Seed_64;
                      T0 : Polyveck; S1 : Polyvecl; S2 : Polyveck) is
      B : Buf_416;
      E : Buf_128;
   begin
      for I in 0 .. 31 loop Sk (I) := Rho (I); end loop;
      for I in 0 .. 31 loop Sk (32 + I) := Key (I); end loop;
      for I in 0 .. 63 loop Sk (64 + I) := Tr (I); end loop;
      for V in 0 .. L - 1 loop
         Schild_Mldsa_Pack.Polyeta_Pack (E, S1 (V));
         for I in 0 .. 127 loop Sk (128 + V * 128 + I) := E (I); end loop;
      end loop;
      for V in 0 .. K - 1 loop
         Schild_Mldsa_Pack.Polyeta_Pack (E, S2 (V));
         for I in 0 .. 127 loop Sk (128 + L * 128 + V * 128 + I) := E (I); end loop;
      end loop;
      for V in 0 .. K - 1 loop
         Schild_Mldsa_Pack.Polyt0_Pack (B, T0 (V));
         for I in 0 .. 415 loop
            Sk (128 + L * 128 + K * 128 + V * 416 + I) := B (I);
         end loop;
      end loop;
   end Pack_Sk;

   procedure Unpack_Sk (Rho, Key : out Seed_32; Tr : out Seed_64;
                        T0 : out Polyveck; S1 : out Polyvecl; S2 : out Polyveck;
                        Sk : Buf_Sk) is
      B : Buf_416;
      E : Buf_128;
   begin
      for I in 0 .. 31 loop Rho (I) := Sk (I); end loop;
      for I in 0 .. 31 loop Key (I) := Sk (32 + I); end loop;
      for I in 0 .. 63 loop Tr (I) := Sk (64 + I); end loop;
      for V in 0 .. L - 1 loop
         for I in 0 .. 127 loop E (I) := Sk (128 + V * 128 + I); end loop;
         Schild_Mldsa_Pack.Polyeta_Unpack (S1 (V), E);
      end loop;
      for V in 0 .. K - 1 loop
         for I in 0 .. 127 loop E (I) := Sk (128 + L * 128 + V * 128 + I); end loop;
         Schild_Mldsa_Pack.Polyeta_Unpack (S2 (V), E);
      end loop;
      for V in 0 .. K - 1 loop
         for I in 0 .. 415 loop
            B (I) := Sk (128 + L * 128 + K * 128 + V * 416 + I);
         end loop;
         Schild_Mldsa_Pack.Polyt0_Unpack (T0 (V), B);
      end loop;
   end Unpack_Sk;

   procedure Pack_Sig (Sig : out Buf_Sig; C : Schild_Mldsa_Sample.Seed_48;
                       Z : Polyvecl; H : Polyveck) is
      B : Buf_640;
      Kk : Integer := 0;
   begin
      for I in 0 .. 47 loop Sig (I) := C (I); end loop;
      for V in 0 .. L - 1 loop
         Schild_Mldsa_Pack.Polyz_Pack (B, Z (V));
         for I in 0 .. 639 loop Sig (48 + V * 640 + I) := B (I); end loop;
      end loop;
      for I in 0 .. OMEGA + K - 1 loop
         Sig (48 + L * 640 + I) := 0;
      end loop;
      Kk := 0;
      for I in 0 .. K - 1 loop
         for J in 0 .. 255 loop
            if H (I) (J) /= 0 then
               Sig (48 + L * 640 + Kk) := Unsigned_8 (J);
               Kk := Kk + 1;
            end if;
         end loop;
         Sig (48 + L * 640 + OMEGA + I) := Unsigned_8 (Kk);
      end loop;
   end Pack_Sig;

   function Unpack_Sig (C : out Schild_Mldsa_Sample.Seed_48; Z : out Polyvecl;
                        H : out Polyveck; Sig : Buf_Sig) return Boolean is
      B : Buf_640;
      Kk : Integer := 0;
      Jv : Natural;
   begin
      for I in 0 .. 47 loop C (I) := Sig (I); end loop;
      for V in 0 .. L - 1 loop
         for I in 0 .. 639 loop B (I) := Sig (48 + V * 640 + I); end loop;
         Schild_Mldsa_Pack.Polyz_Unpack (Z (V), B);
      end loop;
      for I in 0 .. K - 1 loop
         H (I) := [others => 0];
      end loop;
      Kk := 0;
      for I in 0 .. K - 1 loop
         if Natural (Sig (48 + L * 640 + OMEGA + I)) < Kk
           or Natural (Sig (48 + L * 640 + OMEGA + I)) > OMEGA
         then
            return False;
         end if;
         for J in Kk .. Natural (Sig (48 + L * 640 + OMEGA + I)) - 1 loop
            Jv := Natural (Sig (48 + L * 640 + J));
            if J > Kk and then Sig (48 + L * 640 + J) <= Sig (48 + L * 640 + J - 1) then
               return False;
            end if;
            H (I) (Jv) := 1;
         end loop;
         Kk := Natural (Sig (48 + L * 640 + OMEGA + I));
      end loop;
      return True;
   end Unpack_Sig;

   procedure Mldsa_Keypair (Pk : out Buf_Pk; Sk : out Buf_Sk; Seed : Seed_32) is
      Inb : Schild_Shake.Byte_Array (0 .. 33);
      Sbuf : Schild_Shake.Byte_Array (0 .. 127);
      Rho, Key : Seed_32;
      Rhoprime, Tr : Seed_64;
      S1 : Polyvecl renames Wk_L(1);
      S1hat : Polyvecl renames Wk_L(2);
      S2 : Polyveck renames Wk_K(1);
      T1 : Polyveck renames Wk_K(2);
      T0 : Polyveck renames Wk_K(3);
   begin
      for I in 0 .. 31 loop Inb (I) := Seed (I); end loop;
      Inb (32) := Unsigned_8 (K);
      Inb (33) := Unsigned_8 (L);
      Schild_Shake.SHAKE256 (Inb, Sbuf);
      for I in 0 .. 31 loop Rho (I) := Sbuf (I); end loop;
      for I in 0 .. 63 loop Rhoprime (I) := Sbuf (32 + I); end loop;
      for I in 0 .. 31 loop Key (I) := Sbuf (96 + I); end loop;

      Matrix_Expand (Mat_Buf, Rho);
      Uniform_Eta_L (S1, Rhoprime, 0);
      Uniform_Eta_K (S2, Rhoprime, Unsigned_16 (L));

      S1hat := S1;
      Polyvecl_Ntt (S1hat);
      Matrix_Pointwise (T1, Mat_Buf, S1hat);
      Schild_Mldsa_Polyvec.Polyveck_Reduce (T1);
      Polyveck_Invntt (T1);
      Schild_Mldsa_Polyvec.Polyveck_Add (T1, T1, S2);
      Schild_Mldsa_Polyvec.Polyveck_Caddq (T1);
      Schild_Mldsa_Polyvec.Polyveck_Power2Round (T1, T0, T1);
      Pack_Pk (Pk, Rho, T1);
      Schild_Shake.SHAKE256 (Pk, Tr);
      Pack_Sk (Sk, Rho, Key, Tr, T0, S1, S2);
   end Mldsa_Keypair;

   procedure Mldsa_Sign (Sig : out Buf_Sig; M : Msg_33; Sk : Buf_Sk;
                         Rnd : Seed_32 := [others => 0]) is
      Rho, Key : Seed_32;
      Tr, Rhoprime, Mu : Seed_64;
      T0 : Polyveck renames Wk_K(3);
      S2 : Polyveck renames Wk_K(1);
      W1 : Polyveck renames Wk_K(4);
      W0 : Polyveck renames Wk_K(5);
      H : Polyveck renames Wk_K(6);
      S1 : Polyvecl renames Wk_L(1);
      Y : Polyvecl renames Wk_L(3);
      Z : Polyvecl renames Wk_L(4);
      Cp : Poly renames Wk_P;
      Cseed : Schild_Mldsa_Sample.Seed_48;
      W1p : Schild_Shake.Byte_Array (0 .. K * 128 - 1);
      Muin : Schild_Shake.Byte_Array (0 .. 98);
      Rhoin : Schild_Shake.Byte_Array (0 .. 127);
      N : Integer_32;
      Nonce : Unsigned_16 := 0;
      Done : Boolean := False;
   begin
      Unpack_Sk (Rho, Key, Tr, T0, S1, S2, Sk);

      for I in 0 .. 63 loop Muin (I) := Tr (I); end loop;
      Muin (64) := 0;
      Muin (65) := 0;
      for I in 0 .. 32 loop Muin (66 + I) := M (I); end loop;
      Schild_Shake.SHAKE256 (Muin, Mu);

      for I in 0 .. 31 loop Rhoin (I) := Key (I); end loop;
      for I in 0 .. 31 loop Rhoin (32 + I) := Rnd (I); end loop;
      for I in 0 .. 63 loop Rhoin (64 + I) := Mu (I); end loop;
      Schild_Shake.SHAKE256 (Rhoin, Rhoprime);

      Matrix_Expand (Mat_Buf, Rho);
      Polyvecl_Ntt (S1);
      Polyveck_Ntt (S2);
      Polyveck_Ntt (T0);

      while not Done loop
         Uniform_Gamma1_L (Y, Rhoprime, Nonce);
         Nonce := Nonce + 1;   --  nonce++ (post-increment by 1)

         Z := Y;
         Polyvecl_Ntt (Z);
         Matrix_Pointwise (W1, Mat_Buf, Z);
         Schild_Mldsa_Polyvec.Polyveck_Reduce (W1);
         Polyveck_Invntt (W1);

         Schild_Mldsa_Polyvec.Polyveck_Caddq (W1);
         Schild_Mldsa_Polyvec.Polyveck_Decompose (W1, W0, W1);
         for I in 0 .. K - 1 loop
            declare
               Bw : Schild_Mldsa_Pack.Buf_W1;
            begin
               Schild_Mldsa_Pack.Polyw1_Pack (Bw, W1 (I));
               for J in 0 .. 127 loop W1p (I * 128 + J) := Bw (J); end loop;
            end;
         end loop;
         declare
            Hin : Schild_Shake.Byte_Array (0 .. 64 + K * 128 - 1);
         begin
            for I in 0 .. 63 loop Hin (I) := Mu (I); end loop;
            for I in 0 .. K * 128 - 1 loop Hin (64 + I) := W1p (I); end loop;
            Schild_Shake.SHAKE256 (Hin, Cseed);
         end;
         Schild_Mldsa_Sample.Poly_Challenge (Cp, Cseed);
         Schild_Mldsa_Ntt.Ntt (Cp);

         Pointwise_Poly_L (Z, Cp, S1);
         Polyvecl_Invntt (Z);
         Schild_Mldsa_Polyvec.Polyvecl_Add (Z, Z, Y);
         Schild_Mldsa_Polyvec.Polyvecl_Reduce (Z);
         if Schild_Mldsa_Polyvec.Polyvecl_Chknorm (Z, GAMMA1 - BETA) /= 0 then
            null;  --  retry
         else
            Pointwise_Poly_K (H, Cp, S2);
            Polyveck_Invntt (H);
            Schild_Mldsa_Polyvec.Polyveck_Sub (W0, W0, H);
            Schild_Mldsa_Polyvec.Polyveck_Reduce (W0);
            if Schild_Mldsa_Polyvec.Polyveck_Chknorm (W0, GAMMA2 - BETA) /= 0 then
               null;  --  retry
            else
               Pointwise_Poly_K (H, Cp, T0);
               Polyveck_Invntt (H);
               Schild_Mldsa_Polyvec.Polyveck_Reduce (H);
               if Schild_Mldsa_Polyvec.Polyveck_Chknorm (H, GAMMA2) /= 0 then
                  null;  --  retry
               else
                  Schild_Mldsa_Polyvec.Polyveck_Add (W0, W0, H);
                  Schild_Mldsa_Polyvec.Polyveck_Make_Hint (H, N, W0, W1);
                  if N > Integer_32 (OMEGA) then
                     null;  --  retry
                  else
                     Pack_Sig (Sig, Cseed, Z, H);
                     Done := True;
                  end if;
               end if;
            end if;
         end if;
      end loop;
   end Mldsa_Sign;

   function Mldsa_Verify (Sig : Buf_Sig; M : Msg_33; Pk : Buf_Pk) return Boolean is
      --  A SPARK function may not write package globals (output global is
      --  forbidden, E0005), so the verify scratch buffers must be locals here;
      --  Mldsa_Keypair/Mldsa_Sign (procedures) keep the static workspace.
      Rho : Seed_32;
      T1, W1, H : Polyveck;
      Z : Polyvecl;
      Cp : Poly;
      C, C2 : Schild_Mldsa_Sample.Seed_48;
      Mu : Seed_64;
      W1p : Schild_Shake.Byte_Array (0 .. K * 128 - 1);
      Muin : Schild_Shake.Byte_Array (0 .. 98);
      Cin : Schild_Shake.Byte_Array (0 .. 64 + K * 128 - 1);
      Ok : Boolean;
   begin
      if not Unpack_Sig (C, Z, H, Sig) then
         return False;
      end if;
      Unpack_Pk (Rho, T1, Pk);
      if Schild_Mldsa_Polyvec.Polyvecl_Chknorm (Z, GAMMA1 - BETA) /= 0 then
         return False;
      end if;

      Schild_Shake.SHAKE256 (Pk, Mu);  --  tr = H(pk)
      for I in 0 .. 63 loop Muin (I) := Mu (I); end loop;
      Muin (64) := 0;
      Muin (65) := 0;
      for I in 0 .. 32 loop Muin (66 + I) := M (I); end loop;
      Schild_Shake.SHAKE256 (Muin, Mu);

      Schild_Mldsa_Sample.Poly_Challenge (Cp, C);

      Polyvecl_Ntt (Z);
      Matrix_Pointwise_Expand (W1, Rho, Z);

      Schild_Mldsa_Ntt.Ntt (Cp);
      Schild_Mldsa_Polyvec.Polyveck_Shiftl (T1);
      Polyveck_Ntt (T1);
      Pointwise_Poly_K (T1, Cp, T1);

      Schild_Mldsa_Polyvec.Polyveck_Sub (W1, W1, T1);
      Schild_Mldsa_Polyvec.Polyveck_Reduce (W1);
      Polyveck_Invntt (W1);

      Schild_Mldsa_Polyvec.Polyveck_Caddq (W1);
      Schild_Mldsa_Polyvec.Polyveck_Use_Hint (W1, W1, H);
      for I in 0 .. K - 1 loop
         declare
            Bw : Schild_Mldsa_Pack.Buf_W1;
         begin
            Schild_Mldsa_Pack.Polyw1_Pack (Bw, W1 (I));
            for J in 0 .. 127 loop W1p (I * 128 + J) := Bw (J); end loop;
         end;
      end loop;

      for I in 0 .. 63 loop Cin (I) := Mu (I); end loop;
      for I in 0 .. K * 128 - 1 loop Cin (64 + I) := W1p (I); end loop;
      Schild_Shake.SHAKE256 (Cin, C2);

      Ok := True;
      for I in 0 .. 47 loop
         if C (I) /= C2 (I) then
            Ok := False;
         end if;
      end loop;
      return Ok;
   end Mldsa_Verify;

end Schild_Mldsa_Sign;
