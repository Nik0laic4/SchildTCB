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

   -- Security levels (0-based, Guest .. Top_Secret).
   type Level is range 0 .. 4;
   Pool_Size : constant := Block_Count / 5;   -- 51 (= 256/5); pool 0 covers superblock
   -- slots 0,1 — the format layer excludes them via the Free bitmap, not here.

   function Pool_Start (L : Level) return Block_Index is
     (Block_Index (L) * Pool_Size);
   function Pool_End (L : Level) return Block_Index is
     (Block_Index (L) * Pool_Size + Pool_Size - 1);
   function In_Pool (I : Block_Index; L : Level) return Boolean is
     (I >= Pool_Start (L) and then I <= Pool_End (L));

   -- Allocate from a specific level's pool (per-level pools, plan §5.2):
   -- allocation for level L is only from pool L.
   function Allocate_Pool
     (Free : Boolean_Array; Reachable : Block_Set; L : Level) return Block_Index
     with Pre  => (for some I in Block_Index => In_Pool (I, L) and Free (I) and not Reachable (I)),
          Post => Free (Allocate_Pool'Result) and not Reachable (Allocate_Pool'Result)
                  and In_Pool (Allocate_Pool'Result, L);

   -- Worst-case CoW reserve (plan §4.4): (D_max+1) nodes + max leaf + bitmap.
   -- The "correctness" (reserve >= actual CoW block count) is a theorem of the
   -- tree + CoW write, proved in the full FS assembly.  Pre bounds the format
   -- constants by Block_Count (so the arithmetic fits).
   function Reserve (D_Max, Node_Blocks, Max_Leaf_Blocks, Bitmap_Blocks : Natural) return Natural
     with Pre => D_Max < Block_Count and Node_Blocks <= Block_Count
                 and Max_Leaf_Blocks <= Block_Count and Bitmap_Blocks <= Block_Count;

   -- Admission control (plan §4.4): admit iff free >= reserve + request (else
   -- ENOSPC); this excludes the "cannot delete, cannot write" deadlock state.
   function Can_Admit (Free_Blocks, Resv, Request : Natural) return Boolean
     with Pre => Free_Blocks <= Block_Count and Resv <= Block_Count and Request <= Block_Count;

end Schild_Fs_Allocator;
