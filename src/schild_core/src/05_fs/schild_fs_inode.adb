-- Copyright (C) 2026 Aleksandr Irganov
-- SPDX-License-Identifier: GPL-2.0-only

package body Schild_Fs_Inode with SPARK_Mode => On is

   function Copy_With_Child
     (S : Sector; K : Entry_Index; B : Block_Index) return Sector
   is
      R : Sector := S;
   begin
      R (K) := Unsigned_8 (B);
      return R;
   end Copy_With_Child;

   procedure Reach_Child_Closure
     (D : in Durable_State; R : Block_Index; J : Entry_Index)
   is
   begin
      null;   -- one clause of Reach_Up_To's Post
   end Reach_Child_Closure;

   procedure Reach_Frame_Disjoint
     (Before, After : in Durable_State; R, R_new : Block_Index; Depth : Natural)
   is
   begin
      Frame_Up_To (Before, After, R, Depth);
   end Reach_Frame_Disjoint;

   procedure Reserved_Not_Reachable
     (D : in Durable_State; R : Block_Index; Depth : Natural)
   is
   begin
      if Depth > 0 and then Kind_Of (D.Content (R)) = Directory then
         for J in 1 .. Max_Entries loop
            Reserved_Not_Reachable (D, Children_Of (D.Content (R)) (J), Depth - 1);
         end loop;
      end if;
      pragma Assert (not Reach_Up_To (D, R, Depth) (0)
                     and not Reach_Up_To (D, R, Depth) (1));
   end Reserved_Not_Reachable;

end Schild_Fs_Inode;
