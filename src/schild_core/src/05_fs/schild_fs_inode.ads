-- Copyright (C) 2026 Aleksandr Irganov
-- SPDX-License-Identifier: GPL-2.0-only

-- Schild TCB — FS v1: inode layer (step 3, CoW assembly) — building blocks.
--
-- Proved here (SMT-friendly):
--   * Copy_With_Child      — one-node copy (kind + children, one child replaced);
--   * Reach_Child_Closure  — a Directory's child subtree is a subset of its tree;
--   * Reach_Frame_Disjoint — the reach set is frame-invariant when the only
--     changed block is disjoint from the tree.
--
-- The STRUCTURAL FACT (the new tree's reachable blocks are a mix of pending
-- blocks and old-tree blocks — the residual of L4) is a TRUSTED residual: a
-- reachability property over arrays, the proof-hostile class documented in
-- docs/technical/SPARK_PROOF_TECHNIQUES.md §10 (F5b).  Assumed here, not
-- proved; Coq/Isabelle is the honest next step.

with Interfaces;        use Interfaces;
with Schild_Disk_Model; use Schild_Disk_Model;
with Schild_Fs_Tree;    use Schild_Fs_Tree;
with Schild_Fs_Format;  use Schild_Fs_Format;   -- Sector

package Schild_Fs_Inode with SPARK_Mode => On is

   subtype Entry_Index is Integer range 1 .. Max_Entries;

   -- Copy S with child K replaced by B: same kind (byte 0) and same children
   -- (bytes 1..4) except child K = B.  Pointers are 8-bit (0..255) — the same
   -- simplification as Decode_Tree_Root / Children_Of.
   function Copy_With_Child
     (S : Sector; K : Entry_Index; B : Block_Index) return Sector
     with Ghost,
          Pre  => B <= 255,
          Post => Copy_With_Child'Result (0) = S (0)
                  and (for all J in 1 .. Max_Entries =>
                         (if J = K then Copy_With_Child'Result (J) = Unsigned_8 (B)
                          else Copy_With_Child'Result (J) = S (J)));

   -- Closure: a Directory's child subtree is a subset of the parent's tree.
   -- (One clause of Reach_Up_To's Post, lifted to a lemma.)
   procedure Reach_Child_Closure
     (D : in Durable_State; R : Block_Index; J : Entry_Index)
     with Ghost,
          Pre  => Kind_Of (D.Content (R)) = Directory,
          Post => (for all I in Block_Index =>
                     (if Reach_Up_To (D, Children_Of (D.Content (R)) (J), Max_Depth - 1) (I)
                      then Reach_Up_To (D, R, Max_Depth) (I)));

   -- Frame: the reach set of R is unchanged when the only changed block (R_new)
   -- is disjoint from R's tree.  (Lifts Frame_Up_To's Pre from the disjointness.)
   procedure Reach_Frame_Disjoint
     (Before, After : in Durable_State; R, R_new : Block_Index; Depth : Natural)
     with Ghost,
          Pre  => not Reach_Up_To (Before, R, Depth) (R_new)
                  and (for all I in Block_Index =>
                         (if I /= R_new then After.Content (I) = Before.Content (I))),
          Post => Reach_Up_To (Before, R, Depth) = Reach_Up_To (After, R, Depth);

   -- FMT discharge: superblock slots 0 and 1 are never reachable from a tree,
   -- provided the format reserves them (no non-Data node points to 0 or 1) and
   -- the tree root is itself not 0 or 1.  Proved by induction on Depth.
   procedure Reserved_Not_Reachable
     (D : in Durable_State; R : Block_Index; Depth : Natural)
     with Ghost,
          Subprogram_Variant => (Decreases => Depth),
          Pre  => R /= 0 and R /= 1
                  and (for all I in Block_Index =>
                         (if Kind_Of (D.Content (I)) /= Data then
                            (for all J in 1 .. Max_Entries =>
                               Children_Of (D.Content (I)) (J) /= 0
                               and Children_Of (D.Content (I)) (J) /= 1))),
          Post => not Reach_Up_To (D, R, Depth) (0)
                  and not Reach_Up_To (D, R, Depth) (1);

end Schild_Fs_Inode;
