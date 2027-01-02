-- Copyright (C) 2026 Aleksandr Irganov
-- SPDX-License-Identifier: GPL-2.0-only

-- Schild TCB — FS v1: operations layer (step 3, top of the stack).
--
-- Read path (proved):
--   * Read_Block — reading a block reachable from the active tree returns its
--     content, and that content is valid (checksum-ok): a read never sees a
--     torn block while the tree satisfies Root_Invariant.
--
-- Write path (CoW): a write allocates fresh blocks (Schild_Fs_Allocator, L1),
-- writes them non-torn (Schild_Fs_Blockio.Write_Verified, L2), encodes the new
-- root (L3) and publishes it via Schild_Fs_Root_Model.Commit.  The new tree's
-- validity once flushed (L4) rests on the STRUCTURAL FACT — a trusted residual
-- (proof-hostile reachability; see Schild_Fs_Inode), to be attempted in
-- Coq/Isabelle.

with Schild_Disk_Model;  use Schild_Disk_Model;
with Schild_Fs_Tree;     use Schild_Fs_Tree;
with Schild_Fs_Root_Model; use Schild_Fs_Root_Model;
with Schild_Fs_Format;   use Schild_Fs_Format;   -- Sector

package Schild_Fs_Ops with SPARK_Mode => On is

   -- Read a block I reachable from the active tree: returns its content; the
   -- content is valid because the tree is valid (Root_Invariant + the active
   -- slot being valid).
   procedure Read_Block
     (D : in Durable_State; Active : Root_Slot; I : in Block_Index; B : out Sector)
     with Pre  => Root_Invariant (D)
                  and D.Valid (Root_Block (Active))
                  and Reach_Up_To (D, Slot_Tree_Root (D, Active), Max_Depth) (I),
          Post => B = D.Content (I) and D.Valid (I);

end Schild_Fs_Ops;
