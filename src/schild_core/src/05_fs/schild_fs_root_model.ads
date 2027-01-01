-- Copyright (C) 2026 Aleksandr Irganov
-- SPDX-License-Identifier: GPL-2.0-only

-- Schild TCB — FS v1: A/B root model (linchpin #2, concrete two-tree).
--
-- Concretizes the trusted ghosts of the v1 spec against the concrete tree
-- (Schild_Fs_Tree):
--   * Reachable     -> Reach_Up_To (D, R, Max_Depth)   [theorem, tree]
--   * Frame_Axiom   -> Frame_Up_To                     [theorem, tree]
--   * Decode_Tree_Root -> reads the tree root from slot byte 0 (0..255, a
--        subset of Block_Index)                        [real serialization]
--   * CoW_Disjoint  -> pending blocks are disjoint from the active tree (L1;
--        witnessed by the allocator: Allocate = CoW = P3)
--   * Root_Invariant -> TWO-TREE safety invariant ("->"): each valid slot's
--        own tree root (A and B are different roots) is fully valid.
--
-- Still trusted — proved by the blockio / CoW / format layers (step 3):
--   * L2   pending writes non-torn (write-verify-retry);
--   * L3   encode -> decode round-trip (Decode_Tree_Root (Encoded) = New_Root.Tree_Root);
--   * L4   the new tree is valid once flushed (All_Valid (Flushed_Durable (D),
--          New_Root.Tree_Root)) — the CoW replacement theorem;
--   * FMT  the superblock slots (0,1) are not reachable from any tree.

with Schild_Disk_Model; use Schild_Disk_Model;
with Schild_Fs_Tree;    use Schild_Fs_Tree;

package Schild_Fs_Root_Model with SPARK_Mode => On is

   type Root_Slot  is (A, B);
   type Generation is mod 2**64;          -- wrap = reformat (format-time concern)

   type Root_Payload is record
      Gen       : Generation;
      Tree_Root : Block_Index;
   end record;

   Root_A_Block : constant Block_Index := 0;   -- superblock slot A
   Root_B_Block : constant Block_Index := 1;   -- superblock slot B

   function Root_Block (S : Root_Slot) return Block_Index is
     (if S = A then Root_A_Block else Root_B_Block);

   function Inactive (S : Root_Slot) return Root_Slot is
     (if S = A then B else A);

   -- Real serialization: tree root = slot byte 0 (0..255, safe subset of
   -- Block_Index).  The full on-disk layout (gen + checksum) is fixed at
   -- format time; here the generation/checksum are abstracted away.
   function Decode_Tree_Root (S : Sector) return Block_Index
     with Ghost,
          Post => Decode_Tree_Root'Result = Block_Index (S (0));

   function Slot_Tree_Root (D : Durable_State; S : Root_Slot) return Block_Index
     with Ghost,
          Post => Slot_Tree_Root'Result = Decode_Tree_Root (D.Content (Root_Block (S)));

   -- Flushed projection: what Flush produces.  A block that is pending is
   -- promoted to its pending data/valid; otherwise it stays durable.
   function Flushed_Content (D : Disk_State; I : Block_Index) return Sector
     with Ghost,
          Post => Flushed_Content'Result =
                    (if D.Volatile.Pending (I) then D.Volatile.Pending_Data (I)
                     else D.Durable.Content (I));

   function Flushed_Valid (D : Disk_State; I : Block_Index) return Boolean
     with Ghost,
          Post => Flushed_Valid'Result =
                    (if D.Volatile.Pending (I) then D.Volatile.Pending_Valid (I)
                     else D.Durable.Valid (I));

   function Flushed_Durable (D : Disk_State) return Durable_State is
     (Content => (for I in Block_Index => Flushed_Content (D, I)),
      Valid   => (for I in Block_Index => Flushed_Valid (D, I)))
     with Ghost,
          Post => (for all I in Block_Index =>
                     (Flushed_Durable'Result.Content (I) = Flushed_Content (D, I)
                      and Flushed_Durable'Result.Valid (I) = Flushed_Valid (D, I)));

   -- All blocks reachable from R are valid (helper, so equality is on the call).
   function All_Valid (D : Durable_State; R : Block_Index) return Boolean
     with Ghost,
          Post => All_Valid'Result =
            (for all I in Block_Index =>
               (if Reach_Up_To (D, R, Max_Depth) (I) then D.Valid (I)));

   -- L1 (CoW = P3): pending blocks are disjoint from the active tree.
   function CoW_Disjoint (D : Disk_State; Active : Root_Slot) return Boolean
     with Ghost,
          Post => CoW_Disjoint'Result =
            (for all I in Block_Index =>
               (if D.Volatile.Pending (I)
                then not Reach_Up_To (D.Durable, Slot_Tree_Root (D.Durable, Active), Max_Depth) (I)));

   -- Safety invariant ("->"): a valid slot => everything reachable from its
   -- tree root is valid.  TWO trees: A and B point to (possibly different)
   -- roots.
   function Root_Invariant (D : Durable_State) return Boolean
     with Ghost,
          Post => Root_Invariant'Result =
            ((if D.Valid (Root_A_Block) then All_Valid (D, Slot_Tree_Root (D, A)))
             and (if D.Valid (Root_B_Block) then All_Valid (D, Slot_Tree_Root (D, B))));

   -- Ghost lemma: slot tree root is a congruence (same slot content => same root).
   procedure Slot_Tree_Root_Frame (Before, After : in Durable_State; S : Root_Slot)
     with Ghost,
          Pre  => Before.Content (Root_Block (S)) = After.Content (Root_Block (S)),
          Post => Slot_Tree_Root (Before, S) = Slot_Tree_Root (After, S);

   -- Ghost lemma: unpack Root_Invariant for one valid slot — its tree is valid.
   procedure Slot_Tree_Valid (D : Durable_State; S : Root_Slot)
     with Ghost,
          Pre  => Root_Invariant (D) and D.Valid (Root_Block (S)),
          Post => All_Valid (D, Slot_Tree_Root (D, S));

   -- Ghost lemma: Flush produces exactly the flushed projection.  The Pre is
   -- Flush's Post (pointwise promotion); the Post is the record equality.
   procedure Flush_Is_Flushed (Before, After : in Disk_State)
     with Ghost,
          Pre  => (for all I in Block_Index =>
                     (if Before.Volatile.Pending (I)
                      then After.Durable.Content (I) = Before.Volatile.Pending_Data (I)
                        and After.Durable.Valid (I) = Before.Volatile.Pending_Valid (I)
                      else After.Durable.Content (I) = Before.Durable.Content (I)
                        and After.Durable.Valid (I) = Before.Durable.Valid (I))),
          Post => After.Durable = Flushed_Durable (Before);

   -- Ghost lemma: All_Valid at R is preserved when the reachable content AND
   -- valid flags are unchanged (uses the Frame_Up_To theorem).
   procedure All_Valid_Frame (Before, After : in Durable_State; R : Block_Index)
     with Ghost,
          Pre  => (for all I in Block_Index =>
                     (if Reach_Up_To (Before, R, Max_Depth) (I)
                      then Before.Content (I) = After.Content (I)
                        and Before.Valid (I) = After.Valid (I))),
          Post => All_Valid (Before, R) = All_Valid (After, R);

   -- Ghost lemma: a block B not reachable from R stays not reachable when the
   -- reachable content is unchanged (uses the Frame_Up_To theorem).
   procedure Not_Reachable_Frame (Before, After : in Durable_State; R, B : Block_Index)
     with Ghost,
          Pre  => not Reach_Up_To (Before, R, Max_Depth) (B)
                  and (for all I in Block_Index =>
                         (if Reach_Up_To (Before, R, Max_Depth) (I)
                          then Before.Content (I) = After.Content (I))),
          Post => not Reach_Up_To (After, R, Max_Depth) (B);

   -- Ghost lemma: flushing a single pending block B that is NOT reachable from
   -- R preserves the reachable content/valid flags of R.  Pre is Flush's Post
   -- for the one-pending-block case; Post is exactly the Pre of All_Valid_Frame.
   procedure Flush_Preserves_Tree (Before, After : in Disk_State; R, B : Block_Index)
     with Ghost,
          Pre  => not Reach_Up_To (Before.Durable, R, Max_Depth) (B)
                  and Before.Volatile.Pending (B)
                  and (for all I in Block_Index =>
                         (if I /= B then not Before.Volatile.Pending (I)))
                  and (for all I in Block_Index =>
                         (if Before.Volatile.Pending (I)
                          then After.Durable.Content (I) = Before.Volatile.Pending_Data (I)
                            and After.Durable.Valid (I) = Before.Volatile.Pending_Valid (I)
                          else After.Durable.Content (I) = Before.Durable.Content (I)
                            and After.Durable.Valid (I) = Before.Durable.Valid (I))),
          Post => (for all I in Block_Index =>
                     (if Reach_Up_To (Before.Durable, R, Max_Depth) (I)
                      then Before.Durable.Content (I) = After.Durable.Content (I)
                        and Before.Durable.Valid (I) = After.Durable.Valid (I)));

   -- Commit: publish a new generation into the inactive slot.
   -- Pre:  current state consistent (L1 CoW, L2 non-torn, L3 round-trip,
   --        L4 new-tree-valid-once-flushed, FMT superblock reservation).
   -- Post: safety "->" holds (both trees) + liveness (the inactive slot now
   --        decodes to the new tree root).
   procedure Commit
     (D        : in out Disk_State;
      New_Root : in     Root_Payload;
      Encoded  : in     Sector;          -- pre-encoded root (format layer)
      Active   : in     Root_Slot)
     with Pre  => Root_Invariant (D.Durable)
                  and D.Durable.Valid (Root_Block (Active))
                  -- L2: pending writes non-torn
                  and (for all I in Block_Index =>
                         (if D.Volatile.Pending (I) then D.Volatile.Pending_Valid (I)))
                  -- L1: CoW
                  and CoW_Disjoint (D, Active)
                  -- L3: round-trip
                  and Decode_Tree_Root (Encoded) = New_Root.Tree_Root
                  -- L4: new tree valid once flushed
                  and All_Valid (Flushed_Durable (D), New_Root.Tree_Root)
                  -- root slots not pending (Flush #1/#2 leave them to us)
                  and not D.Volatile.Pending (Root_A_Block)
                  and not D.Volatile.Pending (Root_B_Block)
                  -- FMT: superblock slots (0,1) not reachable from the active
                  -- tree nor from the new tree
                  and not Reach_Up_To (D.Durable, Slot_Tree_Root (D.Durable, Active), Max_Depth) (Root_A_Block)
                  and not Reach_Up_To (D.Durable, Slot_Tree_Root (D.Durable, Active), Max_Depth) (Root_B_Block)
                  and not Reach_Up_To (Flushed_Durable (D), New_Root.Tree_Root, Max_Depth) (Root_A_Block)
                  and not Reach_Up_To (Flushed_Durable (D), New_Root.Tree_Root, Max_Depth) (Root_B_Block),
          Post => Root_Invariant (D.Durable)
                  and Slot_Tree_Root (D.Durable, Inactive (Active)) = New_Root.Tree_Root;

end Schild_Fs_Root_Model;
