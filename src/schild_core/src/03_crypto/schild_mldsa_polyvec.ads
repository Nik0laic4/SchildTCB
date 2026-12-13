-- Copyright (C) 2026 Aleksandr Irganov
-- SPDX-License-Identifier: GPL-2.0-only
--
-- Schild TCB — ML-DSA polynomial vectors (FIPS 204 / Dilithium polyvec.c).
-- The provable per-coefficient wrappers live here; the matrix expansion,
-- uniform sampling, NTT and pointwise products are trusted seams (Off).

with Interfaces;        use Interfaces;
with Schild_Mldsa_Ntt;
with Schild_Mldsa_Reduce;
with Schild_Mldsa_Poly;

package Schild_Mldsa_Polyvec
  with SPARK_Mode => On
is
   use Schild_Mldsa_Ntt;

   K : constant := 6;   --  ML-DSA-65
   L : constant := 5;

   type Polyvecl is array (0 .. L - 1) of Poly;
   type Polyveck is array (0 .. K - 1) of Poly;

   procedure Polyvecl_Reduce (V : in out Polyvecl)
     with Pre => (for all I in 0 .. L-1 =>
                    (for all J in 0 .. 255 => V (I) (J) in -2**29 .. 2**29));
   procedure Polyvecl_Add (W : in out Polyvecl; U, V : Polyvecl)
     with Pre => (for all I in 0 .. L-1 =>
                    (for all J in 0 .. 255 => U (I) (J) in -2**26 .. 2**26
                                             and V (I) (J) in -2**26 .. 2**26));
   function Polyvecl_Chknorm (V : Polyvecl; B : Integer_32) return Integer_32
     with Pre  => (for all I in 0 .. L-1 =>
                     (for all J in 0 .. 255 => V (I) (J) in -Schild_Mldsa_Reduce.Q .. Schild_Mldsa_Reduce.Q)),
          Post => Polyvecl_Chknorm'Result in 0 .. 1;

   procedure Polyveck_Reduce (V : in out Polyveck)
     with Pre => (for all I in 0 .. K-1 =>
                    (for all J in 0 .. 255 => V (I) (J) in -2**29 .. 2**29));
   procedure Polyveck_Caddq (V : in out Polyveck)
     with Pre => (for all I in 0 .. K-1 =>
                    (for all J in 0 .. 255 => -Schild_Mldsa_Reduce.Q < V (I) (J)
                                             and V (I) (J) < Schild_Mldsa_Reduce.Q));
   procedure Polyveck_Add (W : in out Polyveck; U, V : Polyveck)
     with Pre => (for all I in 0 .. K-1 =>
                    (for all J in 0 .. 255 => U (I) (J) in -2**26 .. 2**26
                                             and V (I) (J) in -2**26 .. 2**26));
   procedure Polyveck_Sub (W : in out Polyveck; U, V : Polyveck)
     with Pre => (for all I in 0 .. K-1 =>
                    (for all J in 0 .. 255 => U (I) (J) in -2**26 .. 2**26
                                             and V (I) (J) in -2**26 .. 2**26));
   procedure Polyveck_Shiftl (V : in out Polyveck)
     with Pre => (for all I in 0 .. K-1 =>
                    (for all J in 0 .. 255 => V (I) (J) in -262144 .. 262143));
   procedure Polyveck_Power2Round (V1, V0 : out Polyveck; V : Polyveck)
     with Pre => (for all I in 0 .. K-1 =>
                    (for all J in 0 .. 255 => 0 <= V (I) (J) and V (I) (J) < Schild_Mldsa_Reduce.Q));
   procedure Polyveck_Decompose (V1, V0 : out Polyveck; V : Polyveck)
     with Pre => (for all I in 0 .. K-1 =>
                    (for all J in 0 .. 255 => 0 <= V (I) (J) and V (I) (J) < Schild_Mldsa_Reduce.Q));
   procedure Polyveck_Make_Hint (H : out Polyveck; Count : out Integer_32;
                                 V0, V1 : Polyveck)
     with Post => Count in 0 .. K * 256
                  and (for all I in 0 .. K-1 => (for all J in 0 .. 255 => H (I) (J) in 0 .. 1));
   procedure Polyveck_Use_Hint (W : out Polyveck; V, H : Polyveck)
     with Pre => (for all I in 0 .. K-1 =>
                    (for all J in 0 .. 255 => 0 <= V (I) (J)
                                             and V (I) (J) < Schild_Mldsa_Reduce.Q
                                             and H (I) (J) in 0 .. 1));
   function Polyveck_Chknorm (V : Polyveck; B : Integer_32) return Integer_32
     with Pre  => (for all I in 0 .. K-1 =>
                     (for all J in 0 .. 255 => V (I) (J) in -Schild_Mldsa_Reduce.Q .. Schild_Mldsa_Reduce.Q)),
          Post => Polyveck_Chknorm'Result in 0 .. 1;

end Schild_Mldsa_Polyvec;
