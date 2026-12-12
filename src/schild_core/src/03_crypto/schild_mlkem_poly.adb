-- Copyright (C) 2026 Aleksandr Irganov
-- SPDX-License-Identifier: GPL-2.0-only

pragma Spark_Mode (On);

with Interfaces; use Interfaces;

package body Schild_Mlkem_Poly is

   procedure Poly_Add (R : out Poly; A, B : Poly) is
   begin
      R := (others => 0);
      for I in 0 .. 255 loop
         R (I) := A (I) + B (I);
         pragma Loop_Invariant (for all J in 0 .. I => R (J) = A (J) + B (J));
      end loop;
   end Poly_Add;

   procedure Poly_Sub (R : out Poly; A, B : Poly) is
   begin
      R := (others => 0);
      for I in 0 .. 255 loop
         R (I) := A (I) - B (I);
         pragma Loop_Invariant (for all J in 0 .. I => R (J) = A (J) - B (J));
      end loop;
   end Poly_Sub;

   procedure Poly_Reduce (R : in out Poly) is
   begin
      for I in 0 .. 255 loop
         R (I) := Barrett_Reduce (R (I));
         pragma Loop_Invariant (for all J in 0 .. I => R (J) in -1664 .. 1664);
      end loop;
   end Poly_Reduce;

   procedure Poly_Tomont (R : in out Poly) is
      F : constant I32 := 1353;  --  2^32 mod 3329
   begin
      for I in 0 .. 255 loop
         R (I) := Montgomery_Reduce (R (I) * F);
         pragma Loop_Invariant (for all J in 0 .. I => R (J) in -1664 .. 1664);
      end loop;
   end Poly_Tomont;

end Schild_Mlkem_Poly;
