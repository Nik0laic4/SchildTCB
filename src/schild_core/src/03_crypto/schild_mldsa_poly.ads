-- Copyright (C) 2026 Aleksandr Irganov
-- SPDX-License-Identifier: GPL-2.0-only
--
-- Schild TCB — ML-DSA polynomial arithmetic (FIPS 204 / Dilithium poly.c).
-- add/sub/shiftl/reduce/caddq are proved at SPARK Level 4; the NTT-domain
-- operations live in Schild_Mldsa_Ntt / Schild_Mldsa_Mont (trusted seams).

with Interfaces;        use Interfaces;
with Schild_Mldsa_Ntt;
with Schild_Mldsa_Reduce;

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

end Schild_Mldsa_Poly;
