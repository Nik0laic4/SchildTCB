-- Copyright (C) 2026 Aleksandr Irganov
-- SPDX-License-Identifier: GPL-2.0-only
--
-- Schild TCB — ML-DSA Montgomery reduction (R = 2^32, QINV trick).  Trusted
-- seam, validated by the ML-DSA KAT (the QINV identity is prover-hostile).

with Interfaces; use Interfaces;
with Schild_Mldsa_Reduce;

package Schild_Mldsa_Mont
  with SPARK_Mode => Off
is
   --  r ≡ A * 2^-32 (mod Q), with -Q < r < Q.
   function Montgomery_Reduce (A : Integer_64) return Integer_32;

   --  Montgomery multiply: A * B * 2^-32 mod Q.
   function Fqmul (A, B : Integer_32) return Integer_32;

end Schild_Mldsa_Mont;
