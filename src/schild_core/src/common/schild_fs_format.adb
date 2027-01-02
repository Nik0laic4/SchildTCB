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
