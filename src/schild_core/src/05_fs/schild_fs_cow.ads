-- Copyright (C) 2026 Aleksandr Irganov
-- SPDX-License-Identifier: GPL-2.0-only

-- Schild TCB — FS v1: CoW assembly layer (step 3, L4).
--
-- Composes the proven pieces — Schild_Disk_Model (D1-D4), Schild_Fs_Tree
-- (Reach_Up_To + Frame_Up_To), Schild_Fs_Root_Model (All_Valid / Flushed_Durable
-- / All_Valid_Frame / Root_Invariant), and later Schild_Fs_Blockio
-- (Write_Verified = L2) — to discharge the trusted Pre-conditions of Commit:
--   * L4: the new tree is valid once flushed (the CoW replacement theorem).
--
-- Lemmas here are GHOST: the mathematical bridge between per-block integrity
-- (blockio) and the tree-level safety invariant (root model).

with Schild_Disk_Model;   use Schild_Disk_Model;
with Schild_Fs_Tree;      use Schild_Fs_Tree;
with Schild_Fs_Root_Model; use Schild_Fs_Root_Model;
with Schild_Fs_Format;    use Schild_Fs_Format;   -- Sector (= operator)

package Schild_Fs_CoW with SPARK_Mode => On is

   -- L4 (part 1): flushing non-torn pending blocks that are all DISJOINT from
   -- tree R preserves All_Valid(R).  This is "the CoW write never corrupts the
   -- active tree": a flush of unrelated new blocks leaves R valid.
   --
   -- Pre: R valid now; every pending block is non-torn (L2) and not reachable
   --      from R (CoW/L1); After is Flush's result from Before.
   -- Post: R is still valid after the flush.
   procedure Flush_Preserves_All_Valid
     (Before, After : in Disk_State; R : Block_Index)
     with Ghost,
          Pre  => All_Valid (Before.Durable, R)
                  and (for all I in Block_Index =>
                         (if Before.Volatile.Pending (I)
                          then not Reach_Up_To (Before.Durable, R, Max_Depth) (I)
                            and Before.Volatile.Pending_Valid (I)))
                  and (for all I in Block_Index =>
                         (if Before.Volatile.Pending (I)
                          then After.Durable.Content (I) = Before.Volatile.Pending_Data (I)
                            and After.Durable.Valid (I) = Before.Volatile.Pending_Valid (I)
                          else After.Durable.Content (I) = Before.Durable.Content (I)
                            and After.Durable.Valid (I) = Before.Durable.Valid (I))),
          Post => All_Valid (After.Durable, R);

   -- L4 (part 2): the new tree is valid once flushed.  Given:
   --   * the active (old) tree is valid — All_Valid (D.Durable, Old_Root);
   --   * every pending block is non-torn (L2) and disjoint from the old tree
   --     (CoW/L1);
   --   * the new tree's blocks are a mix of pending blocks and old-tree blocks
   --     (the CoW construction fact, established by the inode/allocator layer);
   -- conclude All_Valid (Flushed_Durable (D), New_Root) — i.e. Commit's L4 Pre.
   procedure Flush_Establishes_New_Tree_Valid
     (D : in Disk_State; Old_Root, New_Root : Block_Index)
     with Ghost,
          Pre  => All_Valid (D.Durable, Old_Root)
                  and (for all I in Block_Index =>
                         (if D.Volatile.Pending (I) then D.Volatile.Pending_Valid (I)))
                  and (for all I in Block_Index =>
                         (if D.Volatile.Pending (I)
                          then not Reach_Up_To (D.Durable, Old_Root, Max_Depth) (I)))
                  and (for all I in Block_Index =>
                         (if Reach_Up_To (Flushed_Durable (D), New_Root, Max_Depth) (I)
                          then D.Volatile.Pending (I)
                            or else Reach_Up_To (D.Durable, Old_Root, Max_Depth) (I))),
          Post => All_Valid (Flushed_Durable (D), New_Root);

end Schild_Fs_CoW;
