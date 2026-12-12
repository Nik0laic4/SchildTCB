-- Copyright (C) 2026 Aleksandr Irganov
-- SPDX-License-Identifier: GPL-2.0-only

pragma Spark_Mode (On);

package body Schild_Mlkem_Rej is

   procedure Rej_Uniform (Buf : Buf_Rate; R : out Poly; Count : out Natural) is
      Ctr  : Natural := 0;
      Val0 : U16;
      Val1 : U16;
   begin
      R := (others => 0);
      for Pos in 0 .. 55 loop
         Val0 := (U16 (Buf (3 * Pos))
                   or Shift_Left (U16 (Buf (3 * Pos + 1)), 8)) and 16#FFF#;
         Val1 := (Shift_Right (U16 (Buf (3 * Pos + 1)), 4)
                   or Shift_Left (U16 (Buf (3 * Pos + 2)), 4)) and 16#FFF#;

         if Val0 < 3329 and Ctr < 256 then
            R (Ctr) := Coeff (I32 (Val0));
            Ctr := Ctr + 1;
         end if;

         if Val1 < 3329 and Ctr < 256 then
            R (Ctr) := Coeff (I32 (Val1));
            Ctr := Ctr + 1;
         end if;
      end loop;

      Count := Ctr;
   end Rej_Uniform;

end Schild_Mlkem_Rej;
