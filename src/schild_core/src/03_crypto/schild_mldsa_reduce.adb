-- Copyright (C) 2026 Aleksandr Irganov
-- SPDX-License-Identifier: GPL-2.0-only

package body Schild_Mldsa_Reduce is

   R2 : constant Integer_64 := 2**32;  --  Montgomery factor R

   function Montgomery_Reduce (A : Integer_64) return Integer_32 is
      --  t = (A mod 2^32) * QINV mod 2^32 (the low 32 bits of A * QINV),
      --  then (A - t*Q) / 2^32 is exact (t*Q ≡ A mod 2^32).
      T : Integer_64 := (A mod R2) * Integer_64 (QINV) mod R2;
   begin
      if T >= 2**31 then
         T := T - R2;
      end if;
      return Integer_32 ((A - T * Integer_64 (Q)) / R2);
   end Montgomery_Reduce;

   function Reduce32 (A : Integer_32) return Integer_32 is
      X : Integer_32 := A + 2**22;
      T : Integer_32;
   begin
      --  t = floor(X / 2^23)  (C's arithmetic shift >> 23).
      if X >= 0 then
         T := X / 2**23;
      else
         T := -(((-X) + 2**23 - 1) / 2**23);
      end if;
      return A - T * Q;
   end Reduce32;

   function Caddq (A : Integer_32) return Integer_32 is
   begin
      if A < 0 then
         return A + Q;
      else
         return A;
      end if;
   end Caddq;

   function Freeze (A : Integer_32) return Integer_32 is
   begin
      return Caddq (Reduce32 (A));
   end Freeze;

   function Fqmul (A, B : Integer_32) return Integer_32 is
   begin
      return Montgomery_Reduce (Integer_64 (A) * Integer_64 (B));
   end Fqmul;

end Schild_Mldsa_Reduce;
