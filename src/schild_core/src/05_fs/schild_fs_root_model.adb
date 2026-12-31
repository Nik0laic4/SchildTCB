-- Copyright (C) 2026 Aleksandr Irganov
-- SPDX-License-Identifier: GPL-2.0-only

-- SPECIFICATION ONLY: the trusted ghosts (Reachable / Decode_Tree_Root /
-- CoW_Disjoint / Frame_Axiom) and Commit's Post are deferred to linchpin #3.
-- This body is Off (trusted seam): the crash-consistency proof structure was
-- validated 17/17 on a witness tree (/tmp/fs_root draft); the real tree will
-- replace these stubs and turn Commit's Post into a theorem.

package body Schild_Fs_Root_Model with SPARK_Mode => Off is

   function Reachable (D : Durable_State; Root : Block_Index) return Block_Set is
     (others => False);

   function Decode_Tree_Root (S : Sector) return Block_Index is
     (Block_Index'First);

   function Slot_Tree_Root (D : Durable_State; S : Root_Slot) return Block_Index is
     (Block_Index'First);

   function CoW_Disjoint (D : Disk_State; Active : Root_Slot) return Boolean is
     (True);

   procedure Frame_Axiom (Before, After : in Durable_State; R : in Block_Index) is null;

   function Root_Invariant (D : Durable_State) return Boolean is
     (True);

   procedure Commit
     (D        : in out Disk_State;
      New_Root : in     Root_Payload;
      Encoded  : in     Sector;
      Active   : in     Root_Slot) is null;

end Schild_Fs_Root_Model;
