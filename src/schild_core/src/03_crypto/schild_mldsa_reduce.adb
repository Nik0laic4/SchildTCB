-- Copyright (C) 2026 Aleksandr Irganov
-- SPDX-License-Identifier: GPL-2.0-only

pragma Spark_Mode (On);

package body Schild_Mldsa_Reduce is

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

end Schild_Mldsa_Reduce;
