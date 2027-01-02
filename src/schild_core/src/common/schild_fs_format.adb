-- Copyright (C) 2026 Aleksandr Irganov
-- SPDX-License-Identifier: GPL-2.0-only

package body Schild_Fs_Format with SPARK_Mode => On is

   function Checksum (S : Sector) return Unsigned_32 is
   begin
      return Schild_Crc32.CRC32 (Schild_Crc32.Block_Buf (S), Data_Len);
   end Checksum;

   function Stored_Checksum (S : Sector) return Unsigned_32 is
   begin
      return Shift_Left (Unsigned_32 (S (508)), 24) or
             Shift_Left (Unsigned_32 (S (509)), 16) or
             Shift_Left (Unsigned_32 (S (510)), 8) or
             Unsigned_32 (S (511));
   end Stored_Checksum;

   function Is_Valid (S : Sector) return Boolean is
   begin
      return Stored_Checksum (S) = Checksum (S);
   end Is_Valid;

   function Decode_Tree_Root (S : Sector) return Unsigned_8 is
   begin
      return S (0);
   end Decode_Tree_Root;

   function Decode_Kind (S : Sector) return Unsigned_8 is
   begin
      return S (0);
   end Decode_Kind;

   function Decode_Child (S : Sector; J : Positive) return Unsigned_8 is
   begin
      return S (J);
   end Decode_Child;

   function Encode_Block (Kind : Unsigned_8; C1, C2, C3, C4 : Unsigned_8) return Sector is
      S      : Sector := (others => 0);
      Before : Sector;
      C      : Unsigned_32;
   begin
      S (0) := Kind;
      S (1) := C1;
      S (2) := C2;
      S (3) := C3;
      S (4) := C4;
      Before := S;
      C := Checksum (Before);
      S (508) := Unsigned_8 (Shift_Right (C, 24) and 255);
      S (509) := Unsigned_8 (Shift_Right (C, 16) and 255);
      S (510) := Unsigned_8 (Shift_Right (C, 8) and 255);
      S (511) := Unsigned_8 (C and 255);
      -- Ghost frame: bytes 0..507 unchanged, so Checksum (S) = Checksum (Before).
      Schild_Crc32.CRC32_Prefix_Frame
        (Schild_Crc32.Block_Buf (S), Schild_Crc32.Block_Buf (Before), Data_Len);
      return S;
   end Encode_Block;

   function Decode_Name (S : Sector; J : Positive) return Entry_Name is
      R : Entry_Name;
   begin
      for K in 1 .. Entry_Name_Len loop
         R (K) := S (4 + (J - 1) * Entry_Name_Len + K);
      end loop;
      return R;
   end Decode_Name;

   function Lookup_Entry (S : Sector; N : Entry_Name) return Unsigned_8 is
   begin
      for J in 1 .. 4 loop
         pragma Loop_Invariant (for all K in 1 .. J - 1 => Decode_Name (S, K) /= N);
         if Decode_Name (S, J) = N then
            return Unsigned_8 (J);
         end if;
      end loop;
      return 0;
   end Lookup_Entry;

   function Is_Empty_Name (N : Entry_Name) return Boolean is
     (for all K in 1 .. Entry_Name_Len => N (K) = 0);

   function Decode_Data (S : Sector) return Data_Payload is
      R : Data_Payload := (others => 0);
   begin
      for K in 1 .. Data_Payload_Len loop
         pragma Loop_Invariant (for all L in 1 .. K - 1 => R (L) = S (L));
         R (K) := S (K);
      end loop;
      return R;
   end Decode_Data;

   function Encode_Data_Block (Payload : Data_Payload) return Sector is
      S      : Sector := (others => 0);
      Before : Sector;
      C      : Unsigned_32;
   begin
      S (0) := 0;
      for K in 1 .. Data_Payload_Len loop
         pragma Loop_Invariant (for all L in 1 .. K - 1 => S (L) = Payload (L));
         S (K) := Payload (K);
      end loop;
      Before := S;
      C := Checksum (Before);
      S (508) := Unsigned_8 (Shift_Right (C, 24) and 255);
      S (509) := Unsigned_8 (Shift_Right (C, 16) and 255);
      S (510) := Unsigned_8 (Shift_Right (C, 8) and 255);
      S (511) := Unsigned_8 (C and 255);
      -- Ghost frame: bytes 0..507 unchanged, so Checksum (S) = Checksum (Before).
      Schild_Crc32.CRC32_Prefix_Frame
        (Schild_Crc32.Block_Buf (S), Schild_Crc32.Block_Buf (Before), Data_Len);
      return S;
   end Encode_Data_Block;

   function Decode_Level (S : Sector) return Unsigned_8 is (S (5));

   function Decode_Owner (S : Sector) return Unsigned_8 is (S (6));

   function Encode_Inode (C1, C2, C3, C4, Level, Owner : Unsigned_8) return Sector is
      S      : Sector := (others => 0);
      Before : Sector;
      C      : Unsigned_32;
   begin
      S (0) := 1;
      S (1) := C1;
      S (2) := C2;
      S (3) := C3;
      S (4) := C4;
      S (5) := Level;
      S (6) := Owner;
      Before := S;
      C := Checksum (Before);
      S (508) := Unsigned_8 (Shift_Right (C, 24) and 255);
      S (509) := Unsigned_8 (Shift_Right (C, 16) and 255);
      S (510) := Unsigned_8 (Shift_Right (C, 8) and 255);
      S (511) := Unsigned_8 (C and 255);
      -- Ghost frame: bytes 0..507 unchanged, so Checksum (S) = Checksum (Before).
      Schild_Crc32.CRC32_Prefix_Frame
        (Schild_Crc32.Block_Buf (S), Schild_Crc32.Block_Buf (Before), Data_Len);
      return S;
   end Encode_Inode;

   function Encode_Directory
     (C1, C2, C3, C4 : Unsigned_8; N1, N2, N3, N4 : Entry_Name) return Sector is
      S      : Sector := (others => 0);
      Before : Sector;
      C      : Unsigned_32;
   begin
      S (0) := 2;
      S (1) := C1;
      S (2) := C2;
      S (3) := C3;
      S (4) := C4;
      for K in 1 .. Entry_Name_Len loop
         S (4 + K)                     := N1 (K);
         S (4 + Entry_Name_Len + K)     := N2 (K);
         S (4 + 2 * Entry_Name_Len + K) := N3 (K);
         S (4 + 3 * Entry_Name_Len + K) := N4 (K);
      end loop;
      Before := S;
      C := Checksum (Before);
      S (508) := Unsigned_8 (Shift_Right (C, 24) and 255);
      S (509) := Unsigned_8 (Shift_Right (C, 16) and 255);
      S (510) := Unsigned_8 (Shift_Right (C, 8) and 255);
      S (511) := Unsigned_8 (C and 255);
      -- Ghost frame: bytes 0..507 unchanged, so Checksum (S) = Checksum (Before).
      Schild_Crc32.CRC32_Prefix_Frame
        (Schild_Crc32.Block_Buf (S), Schild_Crc32.Block_Buf (Before), Data_Len);
      return S;
   end Encode_Directory;

   function Encode_Root (Tree_Root : Unsigned_8; Gen : Generation) return Sector is
      S      : Sector := (others => 0);
      Before : Sector;
      C      : Unsigned_32;
   begin
      S (0) := Tree_Root;
      S (1) := Unsigned_8 (Shift_Right (Unsigned_64 (Gen), 56) and 255);
      S (2) := Unsigned_8 (Shift_Right (Unsigned_64 (Gen), 48) and 255);
      S (3) := Unsigned_8 (Shift_Right (Unsigned_64 (Gen), 40) and 255);
      S (4) := Unsigned_8 (Shift_Right (Unsigned_64 (Gen), 32) and 255);
      S (5) := Unsigned_8 (Shift_Right (Unsigned_64 (Gen), 24) and 255);
      S (6) := Unsigned_8 (Shift_Right (Unsigned_64 (Gen), 16) and 255);
      S (7) := Unsigned_8 (Shift_Right (Unsigned_64 (Gen), 8) and 255);
      S (8) := Unsigned_8 (Unsigned_64 (Gen) and 255);
      Before := S;
      C := Checksum (Before);
      S (508) := Unsigned_8 (Shift_Right (C, 24) and 255);
      S (509) := Unsigned_8 (Shift_Right (C, 16) and 255);
      S (510) := Unsigned_8 (Shift_Right (C, 8) and 255);
      S (511) := Unsigned_8 (C and 255);
      -- Ghost frame: bytes 0..507 are unchanged, so Checksum (S) = Checksum (Before).
      Schild_Crc32.CRC32_Prefix_Frame
        (Schild_Crc32.Block_Buf (S), Schild_Crc32.Block_Buf (Before), Data_Len);
      return S;
   end Encode_Root;

   function Decode_Generation (S : Sector) return Generation is
   begin
      return Generation (
        Shift_Left (Unsigned_64 (S (1)), 56) or
        Shift_Left (Unsigned_64 (S (2)), 48) or
        Shift_Left (Unsigned_64 (S (3)), 40) or
        Shift_Left (Unsigned_64 (S (4)), 32) or
        Shift_Left (Unsigned_64 (S (5)), 24) or
        Shift_Left (Unsigned_64 (S (6)), 16) or
        Shift_Left (Unsigned_64 (S (7)), 8) or
        Unsigned_64 (S (8)));
   end Decode_Generation;

   function Mount_Choose (Sa, Sb : Sector) return Root_Slot is
      A_Ok  : constant Boolean    := Is_Valid (Sa);
      B_Ok  : constant Boolean    := Is_Valid (Sb);
      A_Gen : constant Generation := Decode_Generation (Sa);
      B_Gen : constant Generation := Decode_Generation (Sb);
   begin
      if A_Ok and then (not B_Ok or else A_Gen >= B_Gen) then
         return A;
      else
         return B;
      end if;
   end Mount_Choose;

end Schild_Fs_Format;
