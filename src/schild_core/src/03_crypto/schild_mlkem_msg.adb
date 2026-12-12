-- Copyright (C) 2026 Aleksandr Irganov
-- SPDX-License-Identifier: GPL-2.0-only

pragma Spark_Mode (On);

with Schild_Mlkem_Ntt_Reduce; use Schild_Mlkem_Ntt_Reduce;

package body Schild_Mlkem_Msg is

   procedure Poly_Frommsg (R : out Poly; Msg : Msg_32) is
   begin
      R := (others => 0);
      for I in 0 .. 31 loop
         for J in 0 .. 7 loop
            if (Shift_Right (U8 (Msg (I)), J) and 1) = 1 then
               R (8 * I + J) := Schild_Mlkem_Ntt_Reduce.Coeff (1665);   --  (Q+1)/2
            else
               R (8 * I + J) := 0;
            end if;
         end loop;
      end loop;
   end Poly_Frommsg;

   procedure Poly_Tomsg (R : out Msg_32; A : Poly) is
      T : Integer_32;
   begin
      R := (others => 0);
      for I in 0 .. 31 loop
         for J in 0 .. 7 loop
            T := Integer_32 (A (8 * I + J)) mod 3329;  --  map to positive
            if ((2 * T + 1664) / 3329) mod 2 = 1 then
               R (I) := R (I) or Shift_Left (Unsigned_8'(1), J);
            end if;
         end loop;
      end loop;
   end Poly_Tomsg;

end Schild_Mlkem_Msg;
