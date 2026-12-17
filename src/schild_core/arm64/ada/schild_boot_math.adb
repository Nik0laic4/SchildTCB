-- Copyright (C) 2026 Aleksandr Irganov
-- SPDX-License-Identifier: GPL-2.0-only

package body Schild_Boot_Math with SPARK_Mode => On is

   function Align_Up (Addr, Align : Word) return Word is
   begin
      return (Addr + Align - 1) and (not (Align - 1));
   end Align_Up;

   function Size_To_Bits (Size : Word) return Word is
   begin
      if Size = 0 then
         return 0;
      end if;

      for K in 0 .. 62 loop
         pragma Loop_Invariant (Size >= Pow2 (Word (K)));
         if Size < Pow2 (Word (K) + 1) then
            return Word (K);
         end if;
      end loop;
      return 63;
   end Size_To_Bits;

end Schild_Boot_Math;
