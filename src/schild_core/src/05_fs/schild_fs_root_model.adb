-- Copyright (C) 2026 Aleksandr Irganov
-- SPDX-License-Identifier: GPL-2.0-only

with Schild_Fs_Tree; use Schild_Fs_Tree;

package body Schild_Fs_Root_Model with SPARK_Mode => On is

   function Decode_Tree_Root (S : Sector) return Block_Index is
   begin
      return Block_Index (S (0));
   end Decode_Tree_Root;

   function Slot_Tree_Root (D : Durable_State; S : Root_Slot) return Block_Index is
   begin
      return Decode_Tree_Root (D.Content (Root_Block (S)));
   end Slot_Tree_Root;

   function Flushed_Content (D : Disk_State; I : Block_Index) return Sector is
   begin
      if D.Volatile.Pending (I) then
         return D.Volatile.Pending_Data (I);
      else
         return D.Durable.Content (I);
      end if;
   end Flushed_Content;

   function Flushed_Valid (D : Disk_State; I : Block_Index) return Boolean is
   begin
      if D.Volatile.Pending (I) then
         return D.Volatile.Pending_Valid (I);
      else
         return D.Durable.Valid (I);
      end if;
   end Flushed_Valid;

   function All_Valid (D : Durable_State; R : Block_Index) return Boolean is
   begin
      return (for all I in Block_Index =>
                (if Reach_Up_To (D, R, Max_Depth) (I) then D.Valid (I)));
   end All_Valid;

   function CoW_Disjoint (D : Disk_State; Active : Root_Slot) return Boolean is
   begin
      return (for all I in Block_Index =>
                (if D.Volatile.Pending (I)
                 then not Reach_Up_To (D.Durable, Slot_Tree_Root (D.Durable, Active), Max_Depth) (I)));
   end CoW_Disjoint;

   function Root_Invariant (D : Durable_State) return Boolean is
   begin
      return ((if D.Valid (Root_A_Block) then All_Valid (D, Slot_Tree_Root (D, A)))
              and (if D.Valid (Root_B_Block) then All_Valid (D, Slot_Tree_Root (D, B))));
   end Root_Invariant;

   procedure Slot_Tree_Root_Frame (Before, After : in Durable_State; S : Root_Slot) is
   begin
      null;
   end Slot_Tree_Root_Frame;

   procedure Slot_Tree_Valid (D : Durable_State; S : Root_Slot) is
   begin
      null;
   end Slot_Tree_Valid;

   procedure Flush_Is_Flushed (Before, After : in Disk_State) is
   begin
      null;
   end Flush_Is_Flushed;

   procedure All_Valid_Frame (Before, After : in Durable_State; R : Block_Index) is
   begin
      Frame_Up_To (Before, After, R, Max_Depth);
   end All_Valid_Frame;

   procedure Not_Reachable_Frame (Before, After : in Durable_State; R, B : Block_Index) is
   begin
      Frame_Up_To (Before, After, R, Max_Depth);
   end Not_Reachable_Frame;

   procedure Flush_Preserves_Tree (Before, After : in Disk_State; R, B : Block_Index) is
   begin
      null;
   end Flush_Preserves_Tree;

   procedure Commit
     (D        : in out Disk_State;
      New_Root : in     Root_Payload;
      Encoded  : in     Sector;
      Active   : in     Root_Slot)
   is
      Pre        : constant Disk_State := D;
      Tree_Active : constant Block_Index := Slot_Tree_Root (Pre.Durable, Active) with Ghost;
   begin
      -- Step 1: flush the data (pending CoW blocks -> durable).
      Flush (D);
      Flush_Is_Flushed (Pre, D);
      pragma Assert (D.Durable = Flushed_Durable (Pre));

      -- Active slot was not pending, so its content (and tree root) is unchanged.
      pragma Assert (D.Durable.Content (Root_Block (Active)) = Pre.Durable.Content (Root_Block (Active)));
      Slot_Tree_Root_Frame (Pre.Durable, D.Durable, Active);
      pragma Assert (Slot_Tree_Root (D.Durable, Active) = Tree_Active);

      -- CoW: pending blocks are disjoint from the active tree, so the active
      -- tree's reachable content and valid flags are unchanged by Flush.
      pragma Assert
        (for all I in Block_Index =>
           (if Reach_Up_To (Pre.Durable, Tree_Active, Max_Depth) (I)
            then Pre.Durable.Content (I) = D.Durable.Content (I)
              and Pre.Durable.Valid (I) = D.Durable.Valid (I)));
      All_Valid_Frame (Pre.Durable, D.Durable, Tree_Active);
      pragma Assert (All_Valid (D.Durable, Tree_Active) = All_Valid (Pre.Durable, Tree_Active));
      Slot_Tree_Valid (Pre.Durable, Active);
      pragma Assert (All_Valid (Pre.Durable, Tree_Active));
      pragma Assert (All_Valid (D.Durable, Tree_Active));

      -- New tree is valid once flushed (L4 + congruence via All_Valid_Frame).
      All_Valid_Frame (D.Durable, Flushed_Durable (Pre), New_Root.Tree_Root);
      pragma Assert (All_Valid (D.Durable, New_Root.Tree_Root));

      -- Step 2: write the new root into the inactive slot (durable untouched).
      declare
         Pre_Write : constant Disk_State := D;
      begin
         Write (D, Root_Block (Inactive (Active)), Encoded);
         pragma Assert (D.Durable = Pre_Write.Durable);
         -- Carry All_Valid through the (durable-preserving) Write.
         All_Valid_Frame (Pre_Write.Durable, D.Durable, Tree_Active);
         All_Valid_Frame (Pre_Write.Durable, D.Durable, New_Root.Tree_Root);
         pragma Assert (All_Valid (D.Durable, Tree_Active));
         pragma Assert (All_Valid (D.Durable, New_Root.Tree_Root));
      end;

      -- Step 3: flush the root slot write.
      declare
         Pre_Flush2 : constant Disk_State := D;
         B : constant Block_Index := Root_Block (Inactive (Active));
      begin
         Flush (D);

         -- The inactive slot now carries Encoded; L3 round-trip decodes it.
         pragma Assert (D.Durable.Content (B) = Encoded);
         pragma Assert (Slot_Tree_Root (D.Durable, Inactive (Active)) = New_Root.Tree_Root);

         -- Only B was pending before Flush #2 (Flush #1 cleared all; Write set only B).
         pragma Assert (Pre_Flush2.Volatile.Pending (B));
         pragma Assert (for all I in Block_Index =>
                          (if I /= B then not Pre_Flush2.Volatile.Pending (I)));

         -- FMT: B not reachable in the active tree (entry), transported to the
         -- pre-Flush-#2 durable state via Frame_Up_To.
         pragma Assert (not Reach_Up_To (Pre.Durable, Tree_Active, Max_Depth) (B));
         pragma Assert
           (for all I in Block_Index =>
              (if Reach_Up_To (Pre.Durable, Tree_Active, Max_Depth) (I)
               then Pre.Durable.Content (I) = Pre_Flush2.Durable.Content (I)));
         Not_Reachable_Frame (Pre.Durable, Pre_Flush2.Durable, Tree_Active, B);
         pragma Assert (not Reach_Up_To (Pre_Flush2.Durable, Tree_Active, Max_Depth) (B));
         Flush_Preserves_Tree (Pre_Flush2, D, Tree_Active, B);
         All_Valid_Frame (Pre_Flush2.Durable, D.Durable, Tree_Active);
         pragma Assert (All_Valid (D.Durable, Tree_Active) = All_Valid (Pre_Flush2.Durable, Tree_Active));
         pragma Assert (All_Valid (D.Durable, Tree_Active));

         -- FMT: B not reachable in the new tree (entry), transported.
         pragma Assert (not Reach_Up_To (Flushed_Durable (Pre), New_Root.Tree_Root, Max_Depth) (B));
         Not_Reachable_Frame (Flushed_Durable (Pre), Pre_Flush2.Durable, New_Root.Tree_Root, B);
         pragma Assert (not Reach_Up_To (Pre_Flush2.Durable, New_Root.Tree_Root, Max_Depth) (B));
         Flush_Preserves_Tree (Pre_Flush2, D, New_Root.Tree_Root, B);
         All_Valid_Frame (Pre_Flush2.Durable, D.Durable, New_Root.Tree_Root);
         pragma Assert (All_Valid (D.Durable, New_Root.Tree_Root) = All_Valid (Pre_Flush2.Durable, New_Root.Tree_Root));
         pragma Assert (All_Valid (D.Durable, New_Root.Tree_Root));

         -- Both slot trees valid => Root_Invariant holds (Post).
         pragma Assert (Root_Invariant (D.Durable));
      end;
   end Commit;

end Schild_Fs_Root_Model;
