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

   function Allocate_Pool
     (Free : Boolean_Array; Reachable : Block_Set; L : Level) return Block_Index
   is
   begin
      for I in Block_Index range Pool_Start (L) .. Pool_End (L) loop
         pragma Loop_Invariant
           (for all J in Block_Index =>
              (if J >= Pool_Start (L) and J < I then not (Free (J) and not Reachable (J))));
         if Free (I) and not Reachable (I) then
            return I;
         end if;
      end loop;
      return Pool_Start (L);
   end Allocate_Pool;

   function Reserve (D_Max, Node_Blocks, Max_Leaf_Blocks, Bitmap_Blocks : Natural) return Natural is
   begin
      return (D_Max + 1) * Node_Blocks + Max_Leaf_Blocks + Bitmap_Blocks;
   end Reserve;

   function Can_Admit (Free_Blocks, Resv, Request : Natural) return Boolean is
   begin
      return Free_Blocks >= Resv + Request;
   end Can_Admit;

end Schild_Fs_Allocator;
