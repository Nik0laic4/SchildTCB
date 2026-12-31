-- Copyright (C) 2026 Aleksandr Irganov
-- SPDX-License-Identifier: GPL-2.0-only

with Interfaces; use Interfaces;

package body Schild_Fs_Tree with SPARK_Mode => On is

   function Kind_Of (S : Sector) return Block_Kind is
   begin
      if S (0) = 0 then
         return Data;
      elsif S (0) = 1 then
         return Inode;
      else
         return Directory;
      end if;
   end Kind_Of;

   function Children_Of (S : Sector) return Child_List is
      Result : Child_List := (others => Block_Index'First);
   begin
      for J in 1 .. Max_Entries loop
         if S (J) /= 0 then
            Result (J) := Block_Index'Last;
         end if;
      end loop;
      return Result;
   end Children_Of;

   function Union (A, B : Block_Set) return Block_Set is
      Result : Block_Set := (others => False);
   begin
      for I in Block_Index loop
         pragma Loop_Invariant
           (for all J in Block_Index => (if J < I then Result (J) = (A (J) or B (J))));
         Result (I) := A (I) or B (I);
      end loop;
      return Result;
   end Union;

   function Reach_Up_To (D : Durable_State; Root : Block_Index; Depth : Natural) return Block_Set is
      Result : Block_Set := (others => False);
      Ch     : constant Child_List := Children_Of (D.Content (Root));
   begin
      Result (Root) := True;
      if Kind_Of (D.Content (Root)) = Directory then
         if Depth > 0 then
            for J in 1 .. Max_Entries loop
               pragma Loop_Invariant (Result (Root));
               pragma Loop_Invariant
                 (for all K in 1 .. J - 1 =>
                    (for all I in Block_Index =>
                       (if Reach_Up_To (D, Ch (K), Depth - 1) (I) then Result (I))));
               pragma Loop_Invariant
                 (for all I in Block_Index =>
                    (if Result (I) then
                       (I = Root or
                        (for some K in 1 .. J - 1 => Reach_Up_To (D, Ch (K), Depth - 1) (I)))));
               Result := Union (Result, Reach_Up_To (D, Ch (J), Depth - 1));
            end loop;
         end if;
      elsif Kind_Of (D.Content (Root)) = Inode then
         for J in 1 .. Max_Entries loop
            Result (Ch (J)) := True;
         end loop;
      end if;
      return Result;
   end Reach_Up_To;

   procedure Frame_Up_To (Before, After : in Durable_State; Root : Block_Index; Depth : Natural) is
      Ch : constant Child_List := Children_Of (Before.Content (Root));
   begin
      if Depth > 0 and Kind_Of (Before.Content (Root)) = Directory then
         for J in 1 .. Max_Entries loop
            pragma Loop_Invariant
              (for all K in 1 .. J - 1 =>
                 Reach_Up_To (Before, Ch (K), Depth - 1) = Reach_Up_To (After, Ch (K), Depth - 1));
            Frame_Up_To (Before, After, Ch (J), Depth - 1);
         end loop;
      end if;
   end Frame_Up_To;

end Schild_Fs_Tree;
