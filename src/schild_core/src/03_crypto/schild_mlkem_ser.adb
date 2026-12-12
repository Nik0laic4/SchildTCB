-- Copyright (C) 2026 Aleksandr Irganov
-- SPDX-License-Identifier: GPL-2.0-only

pragma Spark_Mode (On);

with Interfaces; use Interfaces;

package body Schild_Mlkem_Ser is

   procedure Poly_Tobytes (R : out Buf_384; A : Poly) is
      T0 : Integer_32;
      T1 : Integer_32;
   begin
      R := (others => 0);
      for I in 0 .. 127 loop
         --  Map to a positive representative in 0 .. Q-1.
         T0 := Integer_32 (A (2 * I)) mod 3329;
         T1 := Integer_32 (A (2 * I + 1)) mod 3329;
         R (3 * I)     := U8 (Unsigned_16 (T0) and 16#FF#);
         R (3 * I + 1) := U8 ((Shift_Right (Unsigned_16 (T0), 8)
                                or Shift_Left (Unsigned_16 (T1), 4))
                               and 16#FF#);
         R (3 * I + 2) := U8 (Shift_Right (Unsigned_16 (T1), 4));
      end loop;
   end Poly_Tobytes;

   procedure Poly_Frombytes (R : out Poly; A : Buf_384) is
   begin
      R := (others => 0);
      for I in 0 .. 127 loop
         R (2 * I) := Schild_Mlkem_Ntt_Reduce.Coeff
           (Integer_32 ((Unsigned_16 (A (3 * I))
                          or Shift_Left (Unsigned_16 (A (3 * I + 1)), 8))
                         and 16#FFF#));
         R (2 * I + 1) := Schild_Mlkem_Ntt_Reduce.Coeff
           (Integer_32 ((Shift_Right (Unsigned_16 (A (3 * I + 1)), 4)
                          or Shift_Left (Unsigned_16 (A (3 * I + 2)), 4))
                         and 16#FFF#));
      end loop;
   end Poly_Frombytes;

end Schild_Mlkem_Ser;
