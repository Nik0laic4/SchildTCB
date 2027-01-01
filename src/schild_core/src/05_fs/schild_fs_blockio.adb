-- Copyright (C) 2026 Aleksandr Irganov
-- SPDX-License-Identifier: GPL-2.0-only

package body Schild_Fs_Blockio with SPARK_Mode => On is

   use type Interfaces.Unsigned_32;
   use type Interfaces.Unsigned_8;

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

   function Decode_Tree_Root (S : Sector) return Block_Index is
   begin
      return Block_Index (S (0));
   end Decode_Tree_Root;

   function Encode (Root : Block_Index) return Sector is
      S : Sector := (others => 0);
      C : Unsigned_32;
   begin
      S (0) := Unsigned_8 (Root);
      C := Checksum (S);
      S (508) := Unsigned_8 (Shift_Right (C, 24) and 255);
      S (509) := Unsigned_8 (Shift_Right (C, 16) and 255);
      S (510) := Unsigned_8 (Shift_Right (C, 8) and 255);
      S (511) := Unsigned_8 (C and 255);
      return S;
   end Encode;

   procedure Read_Volatile
     (D  : in     Disk_State;
      I  : in     Block_Index;
      Ok :    out Boolean)
   is
   begin
      if D.Volatile.Pending (I) then
         Ok := D.Volatile.Pending_Valid (I);
      else
         Ok := False;
      end if;
   end Read_Volatile;

   procedure Write_Verified
     (D  : in out Disk_State;
      I  : in     Block_Index;
      B  : in     Sector;
      Ok :    out Boolean)
   is
      Attempts : Natural := 0;
      Read_Ok  : Boolean;
   begin
      Ok := False;
      while Attempts < 3 and then not Ok loop
         Write (D, I, B);
         Read_Volatile (D, I, Read_Ok);
         if Read_Ok then
            Ok := True;
         end if;
         Attempts := Attempts + 1;
      end loop;
   end Write_Verified;

end Schild_Fs_Blockio;
