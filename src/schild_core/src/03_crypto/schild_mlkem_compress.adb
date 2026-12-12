-- Copyright (C) 2026 Aleksandr Irganov
-- SPDX-License-Identifier: GPL-2.0-only

pragma Spark_Mode (On);

package body Schild_Mlkem_Compress is

   procedure Compress_Poly (R : out Buf_128; A : Poly) is
   begin
      R := (others => 0);
      for I in 0 .. 31 loop
         declare
            T : array (0 .. 7) of U8;
         begin
            for J in 0 .. 7 loop
               declare
                  U  : I32 := I32 (A (8 * I + J)) mod 3329;
                  D0 : U32;
               begin
                  --  Round U * 16 / Q (FIPS 203 §4.2.1, d_u = 10).  Ada's mod
                  --  is non-negative, so U is already mapped to 0 .. Q-1.
                  D0 := Shift_Left (U32 (U), 4);
                  D0 := D0 + 1665;
                  D0 := D0 * 80635;          --  wraps mod 2^32 (modular type)
                  D0 := Shift_Right (D0, 28);
                  T (J) := U8 (D0 and 16#F#);
               end;
            end loop;
            R (4 * I + 0) := T (0) or Shift_Left (U8 (T (1)), 4);
            R (4 * I + 1) := T (2) or Shift_Left (U8 (T (3)), 4);
            R (4 * I + 2) := T (4) or Shift_Left (U8 (T (5)), 4);
            R (4 * I + 3) := T (6) or Shift_Left (U8 (T (7)), 4);
         end;
      end loop;
   end Compress_Poly;

   procedure Decompress_Poly (R : out Poly; A : Buf_128) is
   begin
      R := (others => 0);
      for I in 0 .. 127 loop
         declare
            B  : constant U8  := A (I);
            Lo : constant U32 := U32 (B and 16#F#);
            Hi : constant U32 := U32 (Shift_Right (B, 4));
         begin
            R (2 * I)     := Coeff (I32 ((Lo * 3329 + 8) / 16));
            R (2 * I + 1) := Coeff (I32 ((Hi * 3329 + 8) / 16));
         end;
      end loop;
   end Decompress_Poly;

end Schild_Mlkem_Compress;
