-- Copyright (C) 2026 Aleksandr Irganov
-- SPDX-License-Identifier: GPL-2.0-only

pragma Spark_Mode (On);

package body Schild_Mlkem_Ntt_Reduce is

   --  2^-16 mod Q (Montgomery R-inverse).
   Inv_R : constant := 169;

   function Montgomery_Reduce (A : I32) return Coeff is
      R : constant I32 := I32 (I64 (A) * I64 (Inv_R) mod I64 (Q));
   begin
      if R > 1664 then
         return Coeff (R - I32 (Q));
      else
         return Coeff (R);
      end if;
   end Montgomery_Reduce;

   function Barrett_Reduce (A : I32) return Coeff is
      R : constant I32 := A mod I32 (Q);
   begin
      if R > 1664 then
         return Coeff (R - I32 (Q));
      else
         return Coeff (R);
      end if;
   end Barrett_Reduce;

   function Fqmul (A, B : Coeff) return Coeff is
   begin
      return Montgomery_Reduce (I32 (A) * I32 (B));
   end Fqmul;

end Schild_Mlkem_Ntt_Reduce;
