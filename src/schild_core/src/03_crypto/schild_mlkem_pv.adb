-- Copyright (C) 2026 Aleksandr Irganov
-- SPDX-License-Identifier: GPL-2.0-only

pragma Spark_Mode (Off);  --  trusted seam: rejection retry + Off NTT

with Schild_Mlkem_Sym;
with Schild_Shake;
with Schild_Mlkem_Ntt;
with Schild_Mlkem_Poly;
with Schild_Mlkem_Ntt_Reduce; use Schild_Mlkem_Ntt_Reduce;
with Interfaces;              use Interfaces;

package body Schild_Mlkem_Pv is

   procedure Gen_Matrix (A : out Matrix; Seed : Schild_Mlkem_Sym.Seed_32; Transposed : Boolean := False) is
      Buf : Schild_Shake.Byte_Array (0 .. 839);
      V0  : Unsigned_16;
      V1  : Unsigned_16;
   begin
      for I in 0 .. K - 1 loop
         for J in 0 .. K - 1 loop
            --  gen_a: xof(seed, j, i); gen_at: xof(seed, i, j).
            if Transposed then
               Schild_Mlkem_Sym.XOF (Seed, Unsigned_8 (I), Unsigned_8 (J), Buf);
            else
               Schild_Mlkem_Sym.XOF (Seed, Unsigned_8 (J), Unsigned_8 (I), Buf);
            end if;
            declare
               Ctr : Natural := 0;
               Pos : Natural := 0;
            begin
               A (I) (J) := (others => 0);
               while Ctr < 256 and Pos + 3 <= 840 loop
                  V0 := (Unsigned_16 (Buf (Pos))
                          or Shift_Left (Unsigned_16 (Buf (Pos + 1)), 8))
                          and 16#FFF#;
                  V1 := (Shift_Right (Unsigned_16 (Buf (Pos + 1)), 4)
                          or Shift_Left (Unsigned_16 (Buf (Pos + 2)), 4))
                          and 16#FFF#;
                  Pos := Pos + 3;
                  if V0 < 3329 and Ctr < 256 then
                     A (I) (J) (Ctr) := Schild_Mlkem_Ntt_Reduce.Coeff
                                         (Integer_32 (V0));
                     Ctr := Ctr + 1;
                  end if;
                  if V1 < 3329 and Ctr < 256 then
                     A (I) (J) (Ctr) := Schild_Mlkem_Ntt_Reduce.Coeff
                                         (Integer_32 (V1));
                     Ctr := Ctr + 1;
                  end if;
               end loop;
               if Ctr < 256 then
                  --  fail-closed: the XOF window yielded < 256 accepted
                  --  coefficients (probability ~1e-100).  Hang rather than
                  --  emit a zero-padded matrix entry.  (An explicit `raise`
                  --  would pull in the GNAT exception-runtime rcheck helper,
                  --  which the bare-metal runtime does not link.)
                  loop null; end loop;
               end if;
            end;
         end loop;
      end loop;
   end Gen_Matrix;

   procedure Polyvec_Add (R : out Polyvec; X, Y : Polyvec) is
   begin
      for I in 0 .. K - 1 loop
         Schild_Mlkem_Poly.Poly_Add (R (I), X (I), Y (I));
      end loop;
   end Polyvec_Add;

   procedure Polyvec_Ntt (V : in out Polyvec) is
   begin
      for I in 0 .. K - 1 loop
         Schild_Mlkem_Ntt.Poly_Ntt (V (I));
      end loop;
   end Polyvec_Ntt;

   procedure Polyvec_Invntt_Tomont (V : in out Polyvec) is
   begin
      for I in 0 .. K - 1 loop
         Schild_Mlkem_Ntt.Poly_Invntt_Tomont (V (I));
      end loop;
   end Polyvec_Invntt_Tomont;

   procedure Polyvec_Reduce (V : in out Polyvec) is
   begin
      for I in 0 .. K - 1 loop
         Schild_Mlkem_Poly.Poly_Reduce (V (I));
      end loop;
   end Polyvec_Reduce;

   procedure Polyvec_Basemul_Acc (R : out Poly; A, B : Polyvec) is
      T : Poly;
   begin
      Schild_Mlkem_Ntt.Poly_Basemul (R, A (0), B (0));
      for I in 1 .. K - 1 loop
         Schild_Mlkem_Ntt.Poly_Basemul (T, A (I), B (I));
         declare
            Acc : Poly := R;
         begin
            Schild_Mlkem_Poly.Poly_Add (R, Acc, T);
         end;
      end loop;
      Schild_Mlkem_Poly.Poly_Reduce (R);
   end Polyvec_Basemul_Acc;

end Schild_Mlkem_Pv;
