-- Copyright (C) 2026 Aleksandr Irganov
-- SPDX-License-Identifier: GPL-2.0-only

pragma Spark_Mode (On);

package body Schild_Mldsa_Polyvec is

   procedure Polyvecl_Reduce (V : in out Polyvecl) is
   begin
      for I in 0 .. L - 1 loop
         Schild_Mldsa_Poly.Poly_Reduce (V (I));
      end loop;
   end Polyvecl_Reduce;

   procedure Polyvecl_Add (W : in out Polyvecl; U, V : Polyvecl) is
   begin
      for I in 0 .. L - 1 loop
         Schild_Mldsa_Poly.Poly_Add (W (I), U (I), V (I));
      end loop;
   end Polyvecl_Add;

   function Polyvecl_Chknorm (V : Polyvecl; B : Integer_32) return Integer_32 is
   begin
      for I in 0 .. L - 1 loop
         if Schild_Mldsa_Poly.Poly_Chknorm (V (I), B) /= 0 then
            return 1;
         end if;
      end loop;
      return 0;
   end Polyvecl_Chknorm;

   procedure Polyveck_Reduce (V : in out Polyveck) is
   begin
      for I in 0 .. K - 1 loop
         Schild_Mldsa_Poly.Poly_Reduce (V (I));
      end loop;
   end Polyveck_Reduce;

   procedure Polyveck_Caddq (V : in out Polyveck) is
   begin
      for I in 0 .. K - 1 loop
         Schild_Mldsa_Poly.Poly_Caddq (V (I));
      end loop;
   end Polyveck_Caddq;

   procedure Polyveck_Add (W : in out Polyveck; U, V : Polyveck) is
   begin
      for I in 0 .. K - 1 loop
         Schild_Mldsa_Poly.Poly_Add (W (I), U (I), V (I));
      end loop;
   end Polyveck_Add;

   procedure Polyveck_Sub (W : in out Polyveck; U, V : Polyveck) is
   begin
      for I in 0 .. K - 1 loop
         Schild_Mldsa_Poly.Poly_Sub (W (I), U (I), V (I));
      end loop;
   end Polyveck_Sub;

   procedure Polyveck_Shiftl (V : in out Polyveck) is
   begin
      for I in 0 .. K - 1 loop
         Schild_Mldsa_Poly.Poly_Shiftl (V (I));
      end loop;
   end Polyveck_Shiftl;

   procedure Polyveck_Power2Round (V1, V0 : out Polyveck; V : Polyveck) is
   begin
      for I in 0 .. K - 1 loop
         Schild_Mldsa_Poly.Poly_Power2Round (V1 (I), V0 (I), V (I));
      end loop;
   end Polyveck_Power2Round;

   procedure Polyveck_Decompose (V1, V0 : out Polyveck; V : Polyveck) is
   begin
      for I in 0 .. K - 1 loop
         Schild_Mldsa_Poly.Poly_Decompose (V1 (I), V0 (I), V (I));
      end loop;
   end Polyveck_Decompose;

   procedure Polyveck_Make_Hint (H : out Polyveck; Count : out Integer_32;
                                 V0, V1 : Polyveck) is
      S : Integer_32 := 0;
      C : Integer_32;
   begin
      H := (others => (others => 0));
      for I in 0 .. K - 1 loop
         Schild_Mldsa_Poly.Poly_Make_Hint (H (I), C, V0 (I), V1 (I));
         S := S + C;
         pragma Loop_Invariant (S in 0 .. Integer_32 (I + 1) * 256
                                and (for all J in 0 .. I =>
                                       (for all X in 0 .. 255 => H (J) (X) in 0 .. 1)));
      end loop;
      Count := S;
   end Polyveck_Make_Hint;

   procedure Polyveck_Use_Hint (W : out Polyveck; V, H : Polyveck) is
   begin
      for I in 0 .. K - 1 loop
         Schild_Mldsa_Poly.Poly_Use_Hint (W (I), V (I), H (I));
      end loop;
   end Polyveck_Use_Hint;

   function Polyveck_Chknorm (V : Polyveck; B : Integer_32) return Integer_32 is
   begin
      for I in 0 .. K - 1 loop
         if Schild_Mldsa_Poly.Poly_Chknorm (V (I), B) /= 0 then
            return 1;
         end if;
      end loop;
      return 0;
   end Polyveck_Chknorm;

end Schild_Mldsa_Polyvec;
