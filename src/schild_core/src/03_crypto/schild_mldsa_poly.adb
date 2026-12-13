-- Copyright (C) 2026 Aleksandr Irganov
-- SPDX-License-Identifier: GPL-2.0-only

pragma Spark_Mode (On);

package body Schild_Mldsa_Poly is

   procedure Poly_Reduce (A : in out Poly) is
   begin
      for I in 0 .. 255 loop
         A (I) := Schild_Mldsa_Reduce.Reduce32 (A (I));
         pragma Loop_Invariant
           (for all J in 0 .. I =>
              -Integer_64 (Schild_Mldsa_Reduce.Q) < Integer_64 (A (J))
              and Integer_64 (A (J)) < Integer_64 (Schild_Mldsa_Reduce.Q));
      end loop;
   end Poly_Reduce;

   procedure Poly_Caddq (A : in out Poly) is
   begin
      for I in 0 .. 255 loop
         A (I) := Schild_Mldsa_Reduce.Caddq (A (I));
         pragma Loop_Invariant
           (for all J in 0 .. I => 0 <= A (J) and A (J) < Schild_Mldsa_Reduce.Q);
      end loop;
   end Poly_Caddq;

   procedure Poly_Add (C : in out Poly; A, B : Poly) is
   begin
      for I in 0 .. 255 loop
         C (I) := A (I) + B (I);
         pragma Loop_Invariant (for all J in 0 .. I => C (J) = A (J) + B (J));
      end loop;
   end Poly_Add;

   procedure Poly_Sub (C : in out Poly; A, B : Poly) is
   begin
      for I in 0 .. 255 loop
         C (I) := A (I) - B (I);
         pragma Loop_Invariant (for all J in 0 .. I => C (J) = A (J) - B (J));
      end loop;
   end Poly_Sub;

   procedure Poly_Shiftl (A : in out Poly) is
   begin
      for I in 0 .. 255 loop
         A (I) := A (I) * 8192;   --  << D (D = 13)
         pragma Loop_Invariant (for all J in 0 .. I => A (J) = A'Loop_Entry (J) * 8192);
      end loop;
   end Poly_Shiftl;

end Schild_Mldsa_Poly;
