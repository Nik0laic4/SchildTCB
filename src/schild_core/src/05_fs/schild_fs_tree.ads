-- Copyright (C) 2026 Aleksandr Irganov
-- SPDX-License-Identifier: GPL-2.0-only

-- Schild TCB — FS v1: concrete CoW tree (linchpin #3).
--
-- Reachable + the frame axiom as THEOREMS (not trusted ghosts): reachability
-- is the recursive transitive closure of directory/inode pointers, bounded by
-- Max_Depth (D_max); the frame axiom ("Reachable reads only the content of
-- reachable blocks") is proved by induction over the recursion.
--
-- Kind_Of / Children_Of are WITNESS serializations (simplest byte decode) —
-- the real on-disk format (block-type tag, directory entry, inode layout) is
-- the format layer's job; it replaces these witness bodies without changing
-- the reachability / frame structure.

with Schild_Disk_Model; use Schild_Disk_Model;
with Interfaces; use Interfaces;
with Schild_Fs_Format;  use Schild_Fs_Format;   -- Sector

package Schild_Fs_Tree with SPARK_Mode => On is

   type Block_Set is array (Block_Index) of Boolean;

   Max_Entries : constant := 4;    -- placeholder (format constant)
   Max_Depth   : constant := 4;    -- D_max: directory nesting bound
   type Child_List is array (1 .. Max_Entries) of Block_Index;

   type Block_Kind is (Directory, Inode, Data);

   -- Witness decode: block kind (byte 0 = 0 -> Data, 1 -> Inode, else Directory).
   function Kind_Of (S : Sector) return Block_Kind
     with Ghost,
          Post => Kind_Of'Result = (if S (0) = 0 then Data
                                    elsif S (0) = 1 then Inode
                                    else Directory);

   -- Decode a block's pointer list (directory children or inode data blocks):
   -- child J is the J-th byte of the sector (0..255, a subset of Block_Index).
   function Children_Of (S : Sector) return Child_List
     with Ghost,
          Post => (for all J in 1 .. Max_Entries =>
                     Children_Of'Result (J) = Block_Index (S (J)));

   -- Functional union (pointwise OR).
   function Union (A, B : Block_Set) return Block_Set
     with Ghost,
          Post => (for all I in Block_Index => (Union'Result (I) = (A (I) or B (I))));

   -- Reachable within Depth levels:
   --   Directory: recurse into children (Depth-1);
   --   Inode:     include data blocks (leaves);
   --   Data:      leaf.
   function Reach_Up_To (D : Durable_State; Root : Block_Index; Depth : Natural) return Block_Set
     with Ghost,
          Subprogram_Variant => (Decreases => Depth),
          Post => Reach_Up_To'Result (Root)
                  and (for all J in 1 .. Max_Entries =>
                         (if Depth > 0 and Kind_Of (D.Content (Root)) = Directory then
                            (for all I in Block_Index =>
                               (if Reach_Up_To (D, Children_Of (D.Content (Root)) (J), Depth - 1) (I)
                                then Reach_Up_To'Result (I)))))
                  and (if Kind_Of (D.Content (Root)) = Inode then
                         (for all J in 1 .. Max_Entries =>
                            Reach_Up_To'Result (Children_Of (D.Content (Root)) (J))))
                  and (for all I in Block_Index =>
                         (if Reach_Up_To'Result (I) then
                            (I = Root or else
                             (Kind_Of (D.Content (Root)) = Directory and then Depth > 0 and then
                                (for some J in 1 .. Max_Entries =>
                                   Reach_Up_To (D, Children_Of (D.Content (Root)) (J), Depth - 1) (I))) or else
                             (Kind_Of (D.Content (Root)) = Inode and then
                                (for some J in 1 .. Max_Entries =>
                                   Children_Of (D.Content (Root)) (J) = I)))));

   -- Frame (THEOREM): Reach_Up_To reads only the content of reachable blocks.
   procedure Frame_Up_To (Before, After : in Durable_State; Root : Block_Index; Depth : Natural)
     with Ghost,
          Subprogram_Variant => (Decreases => Depth),
          Pre  => (for all I in Block_Index =>
                     (if Reach_Up_To (Before, Root, Depth) (I)
                      then Before.Content (I) = After.Content (I))),
          Post => Reach_Up_To (Before, Root, Depth) = Reach_Up_To (After, Root, Depth);

end Schild_Fs_Tree;
