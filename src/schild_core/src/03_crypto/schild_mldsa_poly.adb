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

   procedure Poly_Power2Round (A1, A0 : out Poly; A : Poly) is
      --  Compute into locals: A1/A0 may alias A (callers pass the same buffer
      --  as IN and OUT, e.g. Polyveck_Power2Round (T1, T0, T1)), so a whole-array
      --  `A1 := (others => 0)` would zero the input before the loop reads it.
      R1, R0 : Poly;
   begin
      R1 := [others => 0];
      R0 := [others => 0];
      for I in 0 .. 255 loop
         Schild_Mldsa_Rounding.Power2Round (R0 (I), R1 (I), A (I));
         pragma Loop_Invariant
           (for all J in 0 .. I => R1 (J) in 0 .. 1023 and R0 (J) in -4096 .. 4096);
      end loop;
      A1 := R1;
      A0 := R0;
   end Poly_Power2Round;

   procedure Poly_Decompose (A1, A0 : out Poly; A : Poly) is
      R1, R0 : Poly;
   begin
      R1 := [others => 0];
      R0 := [others => 0];
      for I in 0 .. 255 loop
         Schild_Mldsa_Rounding.Decompose (R0 (I), R1 (I), A (I));
         pragma Loop_Invariant
           (for all J in 0 .. I =>
              R1 (J) in 0 .. 15
              and R0 (J) in -2 * Schild_Mldsa_Rounding.GAMMA2 .. 2 * Schild_Mldsa_Rounding.GAMMA2);
      end loop;
      A1 := R1;
      A0 := R0;
   end Poly_Decompose;

   procedure Poly_Make_Hint (H : out Poly; Count : out Integer_32; A0, A1 : Poly) is
      S : Integer_32 := 0;
   begin
      H := [others => 0];
      for I in 0 .. 255 loop
         H (I) := Schild_Mldsa_Rounding.Make_Hint (A0 (I), A1 (I));
         S := S + H (I);
         pragma Loop_Invariant
           (S in 0 .. Integer_32 (I) + 1 and (for all J in 0 .. I => H (J) in 0 .. 1));
      end loop;
      Count := S;
   end Poly_Make_Hint;

   procedure Poly_Use_Hint (B : out Poly; A, H : Poly) is
      RB : Poly;
   begin
      RB := [others => 0];
      for I in 0 .. 255 loop
         RB (I) := Schild_Mldsa_Rounding.Use_Hint (A (I), H (I));
         pragma Loop_Invariant (for all J in 0 .. I => RB (J) in 0 .. 15);
      end loop;
      B := RB;
   end Poly_Use_Hint;

   function Poly_Chknorm (A : Poly; B : Integer_32) return Integer_32 is
   begin
      if B > (Schild_Mldsa_Reduce.Q - 1) / 8 then
         return 1;
      end if;
      for I in 0 .. 255 loop
         declare
            T : Integer_32 := (if A (I) < 0 then -A (I) else A (I));
         begin
            if T >= B then
               return 1;
            end if;
         end;
      end loop;
      return 0;
   end Poly_Chknorm;

end Schild_Mldsa_Poly;
