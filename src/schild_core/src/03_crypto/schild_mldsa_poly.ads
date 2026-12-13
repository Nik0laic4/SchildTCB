-- Copyright (C) 2026 Aleksandr Irganov
-- SPDX-License-Identifier: GPL-2.0-only
--
-- Schild TCB — ML-DSA polynomial arithmetic (FIPS 204 / Dilithium poly.c).
-- add/sub/shiftl/reduce/caddq are proved at SPARK Level 4; the NTT-domain
-- operations live in Schild_Mldsa_Ntt / Schild_Mldsa_Mont (trusted seams).

with Interfaces;            use Interfaces;
with Schild_Mldsa_Ntt;
with Schild_Mldsa_Reduce;
with Schild_Mldsa_Rounding;

package Schild_Mldsa_Poly
  with SPARK_Mode => On
is
   use Schild_Mldsa_Ntt;

   procedure Poly_Reduce (A : in out Poly)
     with Pre  => (for all I in 0 .. 255 => A (I) in -2**29 .. 2**29),
          Post => (for all I in 0 .. 255 =>
                     -Integer_64 (Schild_Mldsa_Reduce.Q) < Integer_64 (A (I))
                     and Integer_64 (A (I)) < Integer_64 (Schild_Mldsa_Reduce.Q));

   procedure Poly_Caddq (A : in out Poly)
     with Pre  => (for all I in 0 .. 255 =>
                     -Schild_Mldsa_Reduce.Q < A (I) and A (I) < Schild_Mldsa_Reduce.Q),
          Post => (for all I in 0 .. 255 => 0 <= A (I) and A (I) < Schild_Mldsa_Reduce.Q);

   procedure Poly_Add (C : in out Poly; A, B : Poly)
     with Pre  => (for all I in 0 .. 255 =>
                     A (I) in -2**26 .. 2**26 and B (I) in -2**26 .. 2**26),
          Post => (for all I in 0 .. 255 => C (I) = A (I) + B (I));

   procedure Poly_Sub (C : in out Poly; A, B : Poly)
     with Pre  => (for all I in 0 .. 255 =>
                     A (I) in -2**26 .. 2**26 and B (I) in -2**26 .. 2**26),
          Post => (for all I in 0 .. 255 => C (I) = A (I) - B (I));

   procedure Poly_Shiftl (A : in out Poly)
     with Pre  => (for all I in 0 .. 255 => A (I) in -262144 .. 262143),
          Post => (for all I in 0 .. 255 => A (I) = A'Old (I) * 8192);

   --  Rounding wrappers (proved via Schild_Mldsa_Rounding).
   procedure Poly_Power2Round (A1, A0 : out Poly; A : Poly)
     with Pre  => (for all I in 0 .. 255 => 0 <= A (I) and A (I) < Schild_Mldsa_Reduce.Q),
          Post => (for all I in 0 .. 255 =>
                     A1 (I) in 0 .. 1023 and A0 (I) in -4096 .. 4096);

   procedure Poly_Decompose (A1, A0 : out Poly; A : Poly)
     with Pre  => (for all I in 0 .. 255 => 0 <= A (I) and A (I) < Schild_Mldsa_Reduce.Q),
          Post => (for all I in 0 .. 255 =>
                     A1 (I) in 0 .. 15
                     and A0 (I) in -2 * Schild_Mldsa_Rounding.GAMMA2 .. 2 * Schild_Mldsa_Rounding.GAMMA2);

   procedure Poly_Make_Hint (H : out Poly; Count : out Integer_32; A0, A1 : Poly)
     with Post => Count in 0 .. 256
                  and (for all I in 0 .. 255 => H (I) in 0 .. 1);

   procedure Poly_Use_Hint (B : out Poly; A, H : Poly)
     with Pre  => (for all I in 0 .. 255 =>
                     0 <= A (I) and A (I) < Schild_Mldsa_Reduce.Q and H (I) in 0 .. 1),
          Post => (for all I in 0 .. 255 => B (I) in 0 .. 15);

   function Poly_Chknorm (A : Poly; B : Integer_32) return Integer_32
     with Pre  => (for all I in 0 .. 255 =>
                     A (I) in -Schild_Mldsa_Reduce.Q .. Schild_Mldsa_Reduce.Q),
          Post => Poly_Chknorm'Result in 0 .. 1;

end Schild_Mldsa_Poly;
