-- Copyright (C) 2026 Aleksandr Irganov
-- SPDX-License-Identifier: GPL-2.0-only
--
-- Schild TCB — ML-KEM modular reduction over Z_q, q = 3329 (FIPS 203 / Kyber).
-- Proved at SPARK Level 4 (no runtime error): 32/64-bit modular arithmetic with
-- the coefficient range enforced by the Coeff subtype.  The NTT loops themselves
-- live in Schild_Mlkem_Ntt (trusted seam, KAT-validated).

with Interfaces; use Interfaces;

package Schild_Mlkem_Ntt_Reduce
  with SPARK_Mode => On
is
   Q : constant := 3329;

   subtype I32 is Integer_32;
   subtype I64 is Integer_64;

   --  A coefficient.  The range matches the reference int16_t so the NTT
   --  butterfly sums (which temporarily grow toward ~7*Q) never overflow at
   --  run time; the reductions re-center to -1664..1664.
   subtype Coeff is I32 range -32768 .. 32767;

   --  Montgomery reduction: A * 2^-16 mod Q, centered.  (2^-16 mod Q = 169.)
   function Montgomery_Reduce (A : I32) return Coeff
     with Post => Montgomery_Reduce'Result in -1664 .. 1664;

   --  Barrett reduction: A mod Q, centered (A is a small multiple of Q).
   function Barrett_Reduce (A : I32) return Coeff
     with Post => Barrett_Reduce'Result in -1664 .. 1664;

   --  Montgomery multiplication: A * B * 2^-16 mod Q, centered.
   function Fqmul (A, B : Coeff) return Coeff
     with Post => Fqmul'Result in -1664 .. 1664;

end Schild_Mlkem_Ntt_Reduce;
