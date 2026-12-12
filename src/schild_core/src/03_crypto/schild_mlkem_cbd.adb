-- Copyright (C) 2026 Aleksandr Irganov
-- SPDX-License-Identifier: GPL-2.0-only

pragma Spark_Mode (On);

package body Schild_Mlkem_Cbd is

   --  Load 4 bytes little-endian into a 32-bit word.
   function Load32 (X : Buf_Eta2; I : Natural) return U32 is
   begin
      return U32 (X (4 * I))
             or Shift_Left (U32 (X (4 * I + 1)), 8)
             or Shift_Left (U32 (X (4 * I + 2)), 16)
             or Shift_Left (U32 (X (4 * I + 3)), 24);
   end Load32;

   --  Load 3 bytes little-endian into a 32-bit word (top byte zero).
   function Load24 (X : Buf_Eta3; I : Natural) return U32 is
   begin
      return U32 (X (3 * I))
             or Shift_Left (U32 (X (3 * I + 1)), 8)
             or Shift_Left (U32 (X (3 * I + 2)), 16);
   end Load24;

   procedure Poly_Cbd_Eta2 (R : out Poly; Buf : Buf_Eta2) is
   begin
      R := (others => 0);
      for I in 0 .. 31 loop
         declare
            T : constant U32 := Load32 (Buf, I);
            D : constant U32 := (T and 16#55555555#)
                                  + ((Shift_Right (T, 1)) and 16#55555555#);
         begin
            for J in 0 .. 7 loop
               declare
                  A : constant U32 := (Shift_Right (D, 4 * J)) and 16#3#;
                  B : constant U32 := (Shift_Right (D, 4 * J + 2)) and 16#3#;
               begin
                  R (8 * I + J) := Coeff (I32 (A) - I32 (B));
               end;
            end loop;
         end;
      end loop;
   end Poly_Cbd_Eta2;

   procedure Poly_Cbd_Eta3 (R : out Poly; Buf : Buf_Eta3) is
   begin
      R := (others => 0);
      for I in 0 .. 63 loop
         declare
            T : constant U32 := Load24 (Buf, I);
            D : constant U32 := (T and 16#00249249#)
                                  + ((Shift_Right (T, 1)) and 16#00249249#)
                                  + ((Shift_Right (T, 2)) and 16#00249249#);
         begin
            for J in 0 .. 3 loop
               declare
                  A : constant U32 := (Shift_Right (D, 6 * J)) and 16#7#;
                  B : constant U32 := (Shift_Right (D, 6 * J + 3)) and 16#7#;
               begin
                  R (4 * I + J) := Coeff (I32 (A) - I32 (B));
               end;
            end loop;
         end;
      end loop;
   end Poly_Cbd_Eta3;

end Schild_Mlkem_Cbd;
