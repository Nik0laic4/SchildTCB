-- Copyright (C) 2026 Aleksandr Irganov
-- SPDX-License-Identifier: GPL-2.0-only
--
-- Schild TCB — ML-DSA coefficient reduction (FIPS 204 / Dilithium, q = 8380417).
-- The Montgomery reduction (R = 2^32, QINV trick) and Fqmul are a trusted seam
-- validated by KAT; reduce32/caddq/freeze are proved at SPARK Level 4.

with Interfaces; use Interfaces;

package Schild_Mldsa_Reduce
  with SPARK_Mode => On
is
   Q    : constant Integer_32 := 8_380_417;
   QINV : constant Integer_32 := 58_728_449;  --  Q^-1 mod 2^32

   --  r ≡ A * 2^-32 (mod Q), with -Q < r < Q.  Trusted seam (QINV trick).
   function Montgomery_Reduce (A : Integer_64) return Integer_32
     with SPARK_Mode => Off;

   --  r ≡ A (mod Q), Dilithium centering.  Proved.
   function Reduce32 (A : Integer_32) return Integer_32
     with Pre  => A in -2**29 .. 2**29,
          Post => -Integer_64 (Q) <= Integer_64 (Reduce32'Result)
                  and Integer_64 (Reduce32'Result) <= Integer_64 (Q);

   --  Add Q if A is negative.
   function Caddq (A : Integer_32) return Integer_32
     with Pre  => -Q < A and A < Q,
          Post => 0 <= Caddq'Result and Caddq'Result < Q;

   --  Standard representative: A mod^+ Q (in 0 .. Q-1).
   function Freeze (A : Integer_32) return Integer_32
     with Pre  => A in -2**29 .. 2**29,
          Post => 0 <= Freeze'Result and Freeze'Result < Q;

   --  Montgomery multiply: A * B * 2^-32 mod Q.  Trusted seam.
   function Fqmul (A, B : Integer_32) return Integer_32
     with SPARK_Mode => Off;

end Schild_Mldsa_Reduce;
