-- Copyright (C) 2026 Aleksandr Irganov
-- SPDX-License-Identifier: GPL-2.0-only

-- Schild TCB — FS v1: block I/O layer (track B, step 3).
--
-- Refines Schild_Disk_Model with the crash-consistency mechanics the tree/root
-- layers rely on:
--   * D4 (torn detected): every 512-byte sector carries a 4-byte CRC32 tail
--     over its 508 payload bytes; the FS maps "CRC matches" onto Valid.
--   * L2 (non-torn pending): Write_Verified writes + read-backs the volatile
--     cache + verifies the CRC, retrying so a successful write is non-torn.
--   * L3 (round-trip): the compact root sector stores the tree root in byte 0;
--     Decode_Tree_Root (Encode (Root)) = Root.
--
-- The read-back of the just-written cache is modelled as a GHOST (Read_Volatile):
-- the concrete NVMe driver reads the cache directly, which the abstract
-- Schild_Disk_Model.Read (durable layer) does not expose.

with Interfaces; use Interfaces;
with Schild_Disk_Model; use Schild_Disk_Model;
with Schild_Crc32;

package Schild_Fs_Blockio with SPARK_Mode => On is

   -- Sector layout: 508 payload bytes (0..507) + 4-byte CRC32 tail (508..511).
   Data_Len     : constant := 508;
   Checksum_Off : constant := 508;

   -- D4: CRC32 over the 508 payload bytes of a sector.
   function Checksum (S : Sector) return Unsigned_32
     with Post => Checksum'Result =
       Schild_Crc32.CRC32 (Schild_Crc32.Block_Buf (S), Data_Len);

   -- Read the stored CRC32 tail (bytes 508..511), big-endian.
   function Stored_Checksum (S : Sector) return Unsigned_32
     with Post => Stored_Checksum'Result =
       (Shift_Left (Unsigned_32 (S (508)), 24) or
        Shift_Left (Unsigned_32 (S (509)), 16) or
        Shift_Left (Unsigned_32 (S (510)), 8) or
        Unsigned_32 (S (511)));

   -- D4 helper: a sector is "valid" when its stored CRC matches the payload.
   function Is_Valid (S : Sector) return Boolean
     with Post => Is_Valid'Result = (Stored_Checksum (S) = Checksum (S));

   -- L3: decode the tree root from byte 0 of a sector.
   function Decode_Tree_Root (S : Sector) return Block_Index
     with Post => Decode_Tree_Root'Result = Block_Index (S (0));

   -- L3: encode a tree root into a sector (byte 0 = root; the rest zeroed).
   -- The tree root is stored in ONE byte (0..255) — the same simplification
   -- the root model's Decode_Tree_Root makes; the full 10-bit root (0..1023)
   -- is a follow-up.  (Is_Valid (Encode'Result) — the CRC round-trip — is a
   -- separate follow-up: it needs a frame lemma on CRC32 over bytes 0..507.)
   function Encode (Root : Block_Index) return Sector
     with Pre  => Root <= 255,
          Post => Decode_Tree_Root (Encode'Result) = Root;

   -- L2: write + read-back (the just-written volatile cache) + verify + retry.
   -- On success the pending write is non-torn; on failure (3 attempts) Ok is
   -- False and the caller must NOT proceed to Commit.
   procedure Write_Verified
     (D  : in out Disk_State;
      I  : in     Block_Index;
      B  : in     Sector;
      Ok :    out Boolean)
     with Post => (if Ok then D.Volatile.Pending (I)
                   and then D.Volatile.Pending_Valid (I) = True);

   -- GHOST: read back the just-written volatile cache for write-verify and
   -- report its validity.  This abstracts the NVMe driver's cache read-back +
   -- CRC check: a matching CRC maps onto Pending_Valid = True (D4).
   procedure Read_Volatile
     (D  : in     Disk_State;
      I  : in     Block_Index;
      Ok :    out Boolean)
     with Post => (if D.Volatile.Pending (I)
                   then Ok = D.Volatile.Pending_Valid (I)
                   else Ok = False);

end Schild_Fs_Blockio;
