-- Copyright (C) 2026 Aleksandr Irganov
-- SPDX-License-Identifier: GPL-2.0-only

pragma Spark_Mode (Off);

package body Schild_Mldsa_Mont is

   R2 : constant Integer_64 := 2**32;  --  Montgomery factor R

   function Montgomery_Reduce (A : Integer_64) return Integer_32 is
      --  t = (A mod 2^32) * QINV mod 2^32 (the low 32 bits of A * QINV),
      --  then (A - t*Q) / 2^32 is exact (t*Q ≡ A mod 2^32).
      T : Integer_64 := (A mod R2) * Integer_64 (Schild_Mldsa_Reduce.QINV) mod R2;
   begin
      if T >= 2**31 then
         T := T - R2;
      end if;
      return Integer_32 ((A - T * Integer_64 (Schild_Mldsa_Reduce.Q)) / R2);
   end Montgomery_Reduce;

   function Fqmul (A, B : Integer_32) return Integer_32 is
   begin
      return Montgomery_Reduce (Integer_64 (A) * Integer_64 (B));
   end Fqmul;

end Schild_Mldsa_Mont;
