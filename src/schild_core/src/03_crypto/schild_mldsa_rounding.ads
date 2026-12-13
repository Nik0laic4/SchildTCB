-- Copyright (C) 2026 Aleksandr Irganov
-- SPDX-License-Identifier: GPL-2.0-only
--
-- Schild TCB — ML-DSA rounding (FIPS 204 / Dilithium): power2round, decompose,
-- make_hint, use_hint.  Proved at SPARK Level 4.

with Interfaces;        use Interfaces;
with Schild_Mldsa_Reduce;

package Schild_Mldsa_Rounding
  with SPARK_Mode => On
is
   D      : constant Integer_32 := 13;
   GAMMA2 : constant Integer_32 := (Schild_Mldsa_Reduce.Q - 1) / 32;  --  261888

   --  a mod^+ Q = a1*2^D + a0, with -2^(D-1) < a0 <= 2^(D-1).
   procedure Power2Round (A0, A1 : out Integer_32; A : Integer_32)
     with Pre  => 0 <= A and A < Schild_Mldsa_Reduce.Q,
          Post => A1 >= 0 and A1 <= 1023 and A0 >= -4096 and A0 <= 4096;

   --  a mod^+ Q = a1*ALPHA + a0, with -ALPHA/2 < a0 <= ALPHA/2 (special case
   --  a1 = (Q-1)/ALPHA folds to a1 = 0, a0 < 0).
   procedure Decompose (A0, A1 : out Integer_32; A : Integer_32)
     with Pre  => 0 <= A and A < Schild_Mldsa_Reduce.Q,
          Post => A1 >= 0 and A1 <= 15 and A0 >= -2 * GAMMA2 and A0 <= 2 * GAMMA2;

   function Make_Hint (A0, A1 : Integer_32) return Integer_32
     with Post => Make_Hint'Result = 0 or Make_Hint'Result = 1;

   function Use_Hint (A : Integer_32; Hint : Integer_32) return Integer_32
     with Pre  => 0 <= A and A < Schild_Mldsa_Reduce.Q and (Hint = 0 or Hint = 1),
          Post => Use_Hint'Result >= 0 and Use_Hint'Result <= 15;

end Schild_Mldsa_Rounding;
