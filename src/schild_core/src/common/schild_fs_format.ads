-- Copyright (C) 2026 Aleksandr Irganov
-- SPDX-License-Identifier: GPL-2.0-only

-- Schild TCB — FS format primitives (linkable leaf).
--
-- The executable half of the FS format: the 512-byte sector type, the A/B root
-- slot + generation, the CRC32 checksum and the mount choice.  These are the
-- primitives the FS daemon calls directly (Mount_Choose over two read sectors),
-- so they live in a leaf package that depends only on Schild_Crc32 — NOT on the
-- proof-only tree / disk model.  The proof layers (Schild_Fs_Blockio /
-- Schild_Fs_Mount) reuse these instead of redefining them.

with Interfaces; use Interfaces;
with Schild_Crc32;

package Schild_Fs_Format with SPARK_Mode => On is

   Block_Size : constant := 512;
   type Sector is array (0 .. Block_Size - 1) of Unsigned_8;

   type Root_Slot is (A, B);
   function Inactive (S : Root_Slot) return Root_Slot is (if S = A then B else A);

   type Generation is mod 2**64;

   -- Sector layout: 508 payload bytes (0..507) + 4-byte CRC32 tail (508..511).
   Data_Len : constant := 508;

   function Checksum (S : Sector) return Unsigned_32
     with Post => Checksum'Result =
       Schild_Crc32.CRC32 (Schild_Crc32.Block_Buf (S), Data_Len);

   function Stored_Checksum (S : Sector) return Unsigned_32
     with Post => Stored_Checksum'Result =
       (Shift_Left (Unsigned_32 (S (508)), 24) or
        Shift_Left (Unsigned_32 (S (509)), 16) or
        Shift_Left (Unsigned_32 (S (510)), 8) or
        Unsigned_32 (S (511)));

   function Is_Valid (S : Sector) return Boolean
     with Post => Is_Valid'Result = (Stored_Checksum (S) = Checksum (S));

   -- Root sector: byte 0 = tree root (8-bit, 0..255); bytes 1..8 = generation.
   function Decode_Tree_Root (S : Sector) return Unsigned_8
     with Post => Decode_Tree_Root'Result = S (0);

   -- Tree block format: byte 0 = kind tag (0=Data, 1=Inode, else=Directory),
   -- bytes 1..4 = child pointers (0..255, a subset of Block_Index).  The proof
   -- layer's witness Kind_Of/Children_Of mirrors these; a later refinement will
   -- have the proof layer reuse this decode (it currently owns its own copy).
   function Decode_Kind (S : Sector) return Unsigned_8
     with Post => Decode_Kind'Result = S (0);

   function Decode_Child (S : Sector; J : Positive) return Unsigned_8
     with Pre  => J <= 4,
          Post => Decode_Child'Result = S (J);

   -- Encode a tree block: byte 0 = kind tag, bytes 1..4 = child pointers,
   -- bytes 508..511 = CRC32 over 0..507.  (Same frame lemma as Encode_Root.)
   function Encode_Block (Kind : Unsigned_8; C1, C2, C3, C4 : Unsigned_8) return Sector
     with Post => Decode_Kind (Encode_Block'Result) = Kind
                  and then Decode_Child (Encode_Block'Result, 1) = C1
                  and then Decode_Child (Encode_Block'Result, 2) = C2
                  and then Decode_Child (Encode_Block'Result, 3) = C3
                  and then Decode_Child (Encode_Block'Result, 4) = C4
                  and then Is_Valid (Encode_Block'Result);

   -- Directory entry name (fixed 8 bytes, ASCII, null-padded; v1).  In a
   -- Directory block, name J lives at bytes 5+(J-1)*8 .. 4+J*8 (byte 0 = kind,
   -- bytes 1..4 = children).
   Entry_Name_Len : constant := 8;
   type Entry_Name is array (1 .. Entry_Name_Len) of Unsigned_8;

   function Decode_Name (S : Sector; J : Positive) return Entry_Name
     with Pre  => J <= 4,
          Post => (for all K in 1 .. Entry_Name_Len =>
                     Decode_Name'Result (K) = S (4 + (J - 1) * Entry_Name_Len + K));

   -- Entry index (1..4) whose name equals N, or 0 if none match.
   function Lookup_Entry (S : Sector; N : Entry_Name) return Unsigned_8
     with Post => (if Lookup_Entry'Result in 1 .. 4
                   then Decode_Name (S, Positive (Lookup_Entry'Result)) = N)
                  and (if Lookup_Entry'Result = 0
                       then (for all J in 1 .. 4 => Decode_Name (S, J) /= N));

   -- A name is "empty" iff all its bytes are 0 (a free directory entry).
   function Is_Empty_Name (N : Entry_Name) return Boolean
     with Post => Is_Empty_Name'Result =
                  (for all K in 1 .. Entry_Name_Len => N (K) = 0);

   -- Data block payload (byte 0 = kind tag 0; bytes 1..507 = data; 508..511 = CRC).
   Data_Payload_Len : constant := 507;
   type Data_Payload is array (1 .. Data_Payload_Len) of Unsigned_8;

   function Decode_Data (S : Sector) return Data_Payload
     with Post => (for all K in 1 .. Data_Payload_Len => Decode_Data'Result (K) = S (K));

   function Encode_Data_Block (Payload : Data_Payload) return Sector
     with Post => Decode_Kind (Encode_Data_Block'Result) = 0
                  and then Decode_Data (Encode_Data_Block'Result) = Payload
                  and then Is_Valid (Encode_Data_Block'Result);

   -- Inode metadata (per-file MLS, R23): byte 0 = kind 1, bytes 1..4 = data
   -- pointers, byte 5 = level, byte 6 = owner.
   function Decode_Level (S : Sector) return Unsigned_8
     with Post => Decode_Level'Result = S (5);

   function Decode_Owner (S : Sector) return Unsigned_8
     with Post => Decode_Owner'Result = S (6);

   function Encode_Inode (C1, C2, C3, C4, Level, Owner : Unsigned_8) return Sector
     with Post => Decode_Kind (Encode_Inode'Result) = 1
                  and then Decode_Child (Encode_Inode'Result, 1) = C1
                  and then Decode_Child (Encode_Inode'Result, 2) = C2
                  and then Decode_Child (Encode_Inode'Result, 3) = C3
                  and then Decode_Child (Encode_Inode'Result, 4) = C4
                  and then Decode_Level (Encode_Inode'Result) = Level
                  and then Decode_Owner (Encode_Inode'Result) = Owner
                  and then Is_Valid (Encode_Inode'Result);

   -- Encode a Directory block: kind 2, children C1..C4, names N1..N4, CRC.
   function Encode_Directory
     (C1, C2, C3, C4 : Unsigned_8; N1, N2, N3, N4 : Entry_Name) return Sector
     with Post => Decode_Kind (Encode_Directory'Result) = 2
                  and then Decode_Child (Encode_Directory'Result, 1) = C1
                  and then Decode_Child (Encode_Directory'Result, 2) = C2
                  and then Decode_Child (Encode_Directory'Result, 3) = C3
                  and then Decode_Child (Encode_Directory'Result, 4) = C4
                  and then Decode_Name (Encode_Directory'Result, 1) = N1
                  and then Decode_Name (Encode_Directory'Result, 2) = N2
                  and then Decode_Name (Encode_Directory'Result, 3) = N3
                  and then Decode_Name (Encode_Directory'Result, 4) = N4
                  and then Is_Valid (Encode_Directory'Result);

   function Decode_Generation (S : Sector) return Generation
     with Post => Decode_Generation'Result =
       Generation (Shift_Left (Unsigned_64 (S (1)), 56) or
                   Shift_Left (Unsigned_64 (S (2)), 48) or
                   Shift_Left (Unsigned_64 (S (3)), 40) or
                   Shift_Left (Unsigned_64 (S (4)), 32) or
                   Shift_Left (Unsigned_64 (S (5)), 24) or
                   Shift_Left (Unsigned_64 (S (6)), 16) or
                   Shift_Left (Unsigned_64 (S (7)), 8) or
                   Unsigned_64 (S (8)));

   -- Encode a valid root sector: byte 0 = tree root, bytes 1..8 = generation
   -- (big-endian), bytes 508..511 = CRC32 over 0..507.
   function Encode_Root (Tree_Root : Unsigned_8; Gen : Generation) return Sector
     with Post => Decode_Tree_Root (Encode_Root'Result) = Tree_Root
                  and then Decode_Generation (Encode_Root'Result) = Gen
                  and then Is_Valid (Encode_Root'Result);

   -- Mount choice: the root sector with a valid checksum and the highest
   -- generation.  This is what the FS daemon calls over two read sectors.
   function Mount_Choose (Sa, Sb : Sector) return Root_Slot
     with Pre  => Is_Valid (Sa) or Is_Valid (Sb),
          Post => (Mount_Choose'Result = A
                     and then Is_Valid (Sa)
                     and then (if Is_Valid (Sb)
                               then Decode_Generation (Sa) >= Decode_Generation (Sb)))
                  or else
                  (Mount_Choose'Result = B
                     and then Is_Valid (Sb)
                     and then (if Is_Valid (Sa)
                               then Decode_Generation (Sb) >= Decode_Generation (Sa)));

end Schild_Fs_Format;
