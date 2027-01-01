-- Copyright (C) 2026 Aleksandr Irganov
-- SPDX-License-Identifier: GPL-2.0-only

package body Schild_Fs_Ops with SPARK_Mode => On is

   procedure Read_Block
     (D : in Durable_State; Active : Root_Slot; I : in Block_Index; B : out Sector)
   is
   begin
      -- Unpack Root_Invariant for the active slot: its tree is fully valid.
      Slot_Tree_Valid (D, Active);
      pragma Assert (All_Valid (D, Slot_Tree_Root (D, Active)));

      -- All_Valid's Post: every block reachable from the active root is valid.
      pragma Assert (D.Valid (I));

      B := D.Content (I);
   end Read_Block;

end Schild_Fs_Ops;
