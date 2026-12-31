-- Copyright (C) 2026 Aleksandr Irganov
-- SPDX-License-Identifier: GPL-2.0-only

-- Schild TCB — FS v1: allocator (linchpin #3, CoW = P3).
--
-- Core property: the allocator never returns a block reachable from the live
-- root.  This is exactly the trusted L1 (CoW_Disjoint) in Schild_Fs_Root_Model,
-- made a THEOREM here.  Per-level pools (bitmap cut at format time) and
-- admission control (free >= reserve + request) are the next sub-artifacts.

with Schild_Disk_Model; use Schild_Disk_Model;
with Schild_Fs_Tree; use Schild_Fs_Tree;

package Schild_Fs_Allocator with SPARK_Mode => On is

   -- Allocate a free block that is NOT reachable from the live root.
   function Allocate (Free : Boolean_Array; Reachable : Block_Set) return Block_Index
     with Pre  => (for some I in Block_Index => Free (I) and not Reachable (I)),
          Post => Free (Allocate'Result) and not Reachable (Allocate'Result);

end Schild_Fs_Allocator;
