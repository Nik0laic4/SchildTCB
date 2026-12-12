-- Copyright (C) 2026 Aleksandr Irganov
-- SPDX-License-Identifier: GPL-2.0-only

pragma Spark_Mode (On);

package body Schild_Mlkem_Pvc is

   --  Round one coefficient to 10 bits: round(u * 2^10 / Q).
   function Compress10 (C : Schild_Mlkem_Ntt_Reduce.Coeff) return U16 is
      T : U64 := U64 (Integer_32 (C) mod 3329);
   begin
      T := Shift_Left (T, 10) + 1665;
      T := T * 1290167;
      T := Shift_Right (T, 32);
      return U16 (T and 16#3FF#);
   end Compress10;

   procedure Polyvec_Tobytes (R : out Buf_1152; V : Polyvec) is
      B : Buf_384;
   begin
      R := (others => 0);
      for I in 0 .. K - 1 loop
         Poly_Tobytes (B, V (I));
         for J in 0 .. 383 loop
            R (I * 384 + J) := B (J);
         end loop;
      end loop;
   end Polyvec_Tobytes;

   procedure Polyvec_Frombytes (V : out Polyvec; A : Buf_1152) is
      B : Buf_384;
   begin
      for I in 0 .. K - 1 loop
         for J in 0 .. 383 loop
            B (J) := A (I * 384 + J);
         end loop;
         Poly_Frombytes (V (I), B);
      end loop;
   end Polyvec_Frombytes;

   procedure Polyvec_Compress (R : out Buf_960; V : Polyvec) is
      T0, T1, T2, T3 : U16;
      Base : Natural;
   begin
      R := (others => 0);
      for I in 0 .. K - 1 loop
         for J in 0 .. 63 loop
            Base := I * 320 + J * 5;
            T0 := Compress10 (V (I) (4 * J + 0));
            T1 := Compress10 (V (I) (4 * J + 1));
            T2 := Compress10 (V (I) (4 * J + 2));
            T3 := Compress10 (V (I) (4 * J + 3));
            R (Base + 0) := U8 (T0 and 16#FF#);
            R (Base + 1) := U8 ((Shift_Right (T0, 8) or Shift_Left (T1, 2))
                                and 16#FF#);
            R (Base + 2) := U8 ((Shift_Right (T1, 6) or Shift_Left (T2, 4))
                                and 16#FF#);
            R (Base + 3) := U8 ((Shift_Right (T2, 4) or Shift_Left (T3, 6))
                                and 16#FF#);
            R (Base + 4) := U8 (Shift_Right (T3, 2) and 16#FF#);
         end loop;
      end loop;
   end Polyvec_Compress;

   procedure Polyvec_Decompress (V : out Polyvec; A : Buf_960) is
      T0, T1, T2, T3 : U16;
      Base : Natural;
   begin
      V := (others => (others => 0));
      for I in 0 .. K - 1 loop
         for J in 0 .. 63 loop
            Base := I * 320 + J * 5;
            T0 := (U16 (A (Base + 0)) or Shift_Left (U16 (A (Base + 1)), 8))
                    and 16#3FF#;
            T1 := (Shift_Right (U16 (A (Base + 1)), 2)
                    or Shift_Left (U16 (A (Base + 2)), 6)) and 16#3FF#;
            T2 := (Shift_Right (U16 (A (Base + 2)), 4)
                    or Shift_Left (U16 (A (Base + 3)), 4)) and 16#3FF#;
            T3 := (Shift_Right (U16 (A (Base + 3)), 6)
                    or Shift_Left (U16 (A (Base + 4)), 2)) and 16#3FF#;
            V (I) (4 * J + 0) := Schild_Mlkem_Ntt_Reduce.Coeff
              (Integer_32 ((U32 (T0) * 3329 + 512) / 1024));
            V (I) (4 * J + 1) := Schild_Mlkem_Ntt_Reduce.Coeff
              (Integer_32 ((U32 (T1) * 3329 + 512) / 1024));
            V (I) (4 * J + 2) := Schild_Mlkem_Ntt_Reduce.Coeff
              (Integer_32 ((U32 (T2) * 3329 + 512) / 1024));
            V (I) (4 * J + 3) := Schild_Mlkem_Ntt_Reduce.Coeff
              (Integer_32 ((U32 (T3) * 3329 + 512) / 1024));
         end loop;
      end loop;
   end Polyvec_Decompress;

end Schild_Mlkem_Pvc;
