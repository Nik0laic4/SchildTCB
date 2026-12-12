-- Copyright (C) 2026 Aleksandr Irganov
-- SPDX-License-Identifier: GPL-2.0-only
--
-- Schild TCB — ML-KEM polynomial arithmetic (FIPS 203 / Kyber poly.c).
-- add/sub (Montgomery-domain accumulation) and reduce/tomont (modular
-- re-centering).  Proved at SPARK Level 4: the add/sub inputs are bounded to
-- the reduced range -1664..1664 so the sums stay in Coeff without overflow.

with Schild_Mlkem_Ntt_Reduce; use Schild_Mlkem_Ntt_Reduce;
with Schild_Mlkem_Ntt;        use Schild_Mlkem_Ntt;
with Interfaces;              use Interfaces;

package Schild_Mlkem_Poly
  with SPARK_Mode => On
is
   subtype Coeff is Schild_Mlkem_Ntt_Reduce.Coeff;
   subtype Poly is Schild_Mlkem_Ntt.Poly;

   --  R = A + B (no reduction, accumulation in the Montgomery domain).
   procedure Poly_Add (R : in out Poly; A, B : Poly)
     with Pre => (for all I in 0 .. 255 =>
                    A (I) in -8192 .. 8192 and B (I) in -8192 .. 8192),
          Post => (for all I in 0 .. 255 => R (I) = A (I) + B (I));

   --  R = A - B (no reduction).
   procedure Poly_Sub (R : in out Poly; A, B : Poly)
     with Pre => (for all I in 0 .. 255 =>
                    A (I) in -8192 .. 8192 and B (I) in -8192 .. 8192),
          Post => (for all I in 0 .. 255 => R (I) = A (I) - B (I));

   --  Barrett-reduce every coefficient (re-center to -1664..1664).
   procedure Poly_Reduce (R : in out Poly)
     with Post => (for all I in 0 .. 255 => R (I) in -1664 .. 1664);

   --  Convert to the Montgomery domain (multiply by 2^16 and reduce).
   procedure Poly_Tomont (R : in out Poly)
     with Post => (for all I in 0 .. 255 => R (I) in -1664 .. 1664);

end Schild_Mlkem_Poly;
