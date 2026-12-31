-- Copyright (C) 2026 Aleksandr Irganov
-- SPDX-License-Identifier: GPL-2.0-only

package body Schild_Fs_Allocator with SPARK_Mode => On is

   function Allocate (Free : Boolean_Array; Reachable : Block_Set) return Block_Index is
   begin
      for I in Block_Index loop
         pragma Loop_Invariant
           (for all J in Block_Index =>
              (if J < I then not (Free (J) and not Reachable (J))));
         if Free (I) and not Reachable (I) then
            return I;
         end if;
      end loop;
      return Block_Index'First;
   end Allocate;

end Schild_Fs_Allocator;
