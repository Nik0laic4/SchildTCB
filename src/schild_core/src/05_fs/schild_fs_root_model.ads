-- Copyright (C) 2026 Aleksandr Irganov
-- SPDX-License-Identifier: GPL-2.0-only

-- Schild TCB — FS v1: A/B root model (linchpin #2, "durable").
--
-- SPECIFICATION ONLY — the crash-consistency proof is deferred to linchpin #3
-- (tree / blockio / format layers).  The proof STRUCTURE was validated 17/17
-- checks on a witness tree (Block_Count=8 + trivial Reachable/Decode; see the
-- /tmp/fs_root draft).  The real tree concretizes Reachable/Decode and re-proves
-- the frame axiom; then this spec's Commit Post becomes a theorem, not a contract.
--
-- Trusted (ghost) abstractions, to be made concrete in linchpin #3:
--   * Reachable        — the set of blocks reachable from a tree root;
--   * Decode_Tree_Root — serialization of a root slot (gen + tree root + checksum);
--   * CoW_Disjoint     — L1 (CoW = P3): pending blocks are disjoint from the
--                        active (live) tree;
--   * Frame_Axiom      — reachability depends only on the content of reachable
--                        blocks.
-- The remaining trusted lemmas are Commit's preconditions: L2 (pending non-torn,
-- write-verify-retry) and L3 (encode->decode round-trip).

with Schild_Disk_Model; use Schild_Disk_Model;

package Schild_Fs_Root_Model with SPARK_Mode => On is

   type Root_Slot  is (A, B);
   type Generation is mod 2**64;          -- wrap = reformat (format-time concern)
   type Block_Set  is array (Block_Index) of Boolean;

   type Root_Payload is record
      Gen       : Generation;
      Tree_Root : Block_Index;
   end record;

   Root_A_Block : constant Block_Index := 0;
   Root_B_Block : constant Block_Index := 1;

   function Root_Block (S : Root_Slot) return Block_Index is
     (if S = A then Root_A_Block else Root_B_Block);

   function Inactive (S : Root_Slot) return Root_Slot is
     (if S = A then B else A);

   -- TRUSTED ghost: reachable set (root self-reachable).
   function Reachable (D : Durable_State; Root : Block_Index) return Block_Set
     with Ghost, Post => Reachable'Result (Root);

   -- TRUSTED ghost: decode the tree root from a root-slot sector.
   function Decode_Tree_Root (S : Sector) return Block_Index with Ghost;

   function Slot_Tree_Root (D : Durable_State; S : Root_Slot) return Block_Index
     with Ghost;

   -- TRUSTED L1 (CoW = P3): pending blocks are disjoint from the active tree.
   function CoW_Disjoint (D : Disk_State; Active : Root_Slot) return Boolean
     with Ghost,
          Post => CoW_Disjoint'Result =
            (for all I in Block_Index =>
               (if D.Volatile.Pending (I)
                then not Reachable (D.Durable, Slot_Tree_Root (D.Durable, Active)) (I)));

   -- TRUSTED frame: agree on reachable content => same reachable set.
   procedure Frame_Axiom (Before, After : in Durable_State; R : in Block_Index)
     with Ghost,
          Pre  => (for all I in Block_Index =>
                     (if Reachable (Before, R) (I) then Before.Content (I) = After.Content (I))),
          Post => Reachable (Before, R) = Reachable (After, R);

   -- Safety invariant ("->"): a valid slot => everything reachable from it is valid.
   function Root_Invariant (D : Durable_State) return Boolean
     with Ghost,
          Post => Root_Invariant'Result =
            (for all S in Root_Slot =>
               (if D.Valid (Root_Block (S))
                then (for all I in Block_Index =>
                        (if Reachable (D, Slot_Tree_Root (D, S)) (I)
                         then D.Valid (I)))));

   -- Commit: publish a new generation into the inactive slot.
   -- Pre: current state consistent (L2 non-torn data, L1 CoW, L3 round-trip).
   -- Post: safety "->" holds + liveness (new root written and valid).
   procedure Commit
     (D        : in out Disk_State;
      New_Root : in     Root_Payload;
      Encoded  : in     Sector;          -- pre-encoded root (format layer)
      Active   : in     Root_Slot)
     with Pre  => Root_Invariant (D.Durable)
                  and D.Durable.Valid (Root_Block (Active))
                  and (for all I in Block_Index =>
                         (if D.Volatile.Pending (I) then D.Volatile.Pending_Valid (I)))  -- L2
                  and CoW_Disjoint (D, Active)                                          -- L1
                  and Decode_Tree_Root (Encoded) = New_Root.Tree_Root,                  -- L3
          Post => Root_Invariant (D.Durable)
                  and Slot_Tree_Root (D.Durable, Inactive (Active)) = New_Root.Tree_Root;

end Schild_Fs_Root_Model;
