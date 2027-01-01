-- Copyright (C) 2026 Aleksandr Irganov
-- SPDX-License-Identifier: GPL-2.0-only

package body Schild_Fs_CoW with SPARK_Mode => On is

   procedure Flush_Preserves_All_Valid
     (Before, After : in Disk_State; R : Block_Index)
   is
   begin
      -- Reachable content AND valid flags of R are unchanged by the flush: a
      -- pending block is disjoint from R, so no block reachable from R is
      -- pending, hence its durable content/valid carry over (flush Post).
      pragma Assert
        (for all I in Block_Index =>
           (if Reach_Up_To (Before.Durable, R, Max_Depth) (I)
            then Before.Durable.Content (I) = After.Durable.Content (I)
              and Before.Durable.Valid (I) = After.Durable.Valid (I)));

      -- Proven frame lemma: reachable content+valid unchanged => All_Valid equal.
      All_Valid_Frame (Before.Durable, After.Durable, R);

      -- Pre gives All_Valid (Before.Durable, R); the frame lemma gives equality;
      -- hence All_Valid (After.Durable, R) holds (the Post).
      pragma Assert (All_Valid (After.Durable, R));
   end Flush_Preserves_All_Valid;

   procedure Flush_Establishes_New_Tree_Valid
     (D : in Disk_State; Old_Root, New_Root : Block_Index)
   is
   begin
      -- Every block reachable from New_Root in the flushed state is valid:
      -- pending -> non-torn (L2); old-tree -> valid by All_Valid (Old_Root)
      -- and not pending (CoW), so Flush carries its durable validity.
      pragma Assert
        (for all I in Block_Index =>
           (if Reach_Up_To (Flushed_Durable (D), New_Root, Max_Depth) (I)
            then Flushed_Valid (D, I)));

      -- Flushed_Durable(D).Valid(I) = Flushed_Valid(D, I) pointwise, hence
      -- All_Valid (Flushed_Durable (D), New_Root) — the L4 Pre of Commit.
      pragma Assert (All_Valid (Flushed_Durable (D), New_Root));
   end Flush_Establishes_New_Tree_Valid;

end Schild_Fs_CoW;
