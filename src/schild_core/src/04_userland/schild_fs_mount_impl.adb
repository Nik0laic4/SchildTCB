-- Copyright (C) 2026 Aleksandr Irganov
-- SPDX-License-Identifier: GPL-2.0-only

with Interfaces; use Interfaces;
with Schild_Nvme;
with Schild_Fs_Format; use Schild_Fs_Format;

package body Schild_Fs_Mount_Impl with SPARK_Mode => Off is

   Root_A_LBA : constant Unsigned_64 := 34;
   Root_B_LBA : constant Unsigned_64 := 35;

   procedure Mount (Active : out Root_Slot; Success : out Boolean) is
      Sa, Sb     : Sector;
      A_Ok, B_Ok : Boolean;
   begin
      Schild_Nvme.Read_Block (Root_A_LBA, A_Ok);
      Sa := Sector (Schild_Nvme.Get_Buffer);
      Schild_Nvme.Read_Block (Root_B_LBA, B_Ok);
      Sb := Sector (Schild_Nvme.Get_Buffer);

      if A_Ok and then B_Ok and then (Is_Valid (Sa) or else Is_Valid (Sb)) then
         Active  := Mount_Choose (Sa, Sb);
         Success := True;
      else
         Active  := A;
         Success := False;
      end if;
   end Mount;

   procedure Format_Root (Success : out Boolean) is
      S            : Sector := Encode_Root (Tree_Root => 0, Gen => 0);
      Ok_A, Ok_B, Ok_F : Boolean;
   begin
      Schild_Nvme.Fill_Buffer (Schild_Nvme.Block_Buf (S));
      Schild_Nvme.Write_Block (Root_A_LBA, Ok_A);
      Schild_Nvme.Write_Block (Root_B_LBA, Ok_B);
      Schild_Nvme.Flush_Block (Ok_F);
      Success := Ok_A and then Ok_B and then Ok_F;
   end Format_Root;

   procedure Read_Tree_Root (Active    : out Root_Slot;
                             Tree_Root : out Unsigned_8;
                             Success   : out Boolean) is
      LBA  : Unsigned_64;
      S    : Sector;
      Ok_M, Ok_R : Boolean;
   begin
      Active    := A;
      Tree_Root := 0;
      Mount (Active, Ok_M);
      if not Ok_M then
         Success := False;
         return;
      end if;
      LBA := (if Active = A then Root_A_LBA else Root_B_LBA);
      Schild_Nvme.Read_Block (LBA, Ok_R);
      S := Sector (Schild_Nvme.Get_Buffer);
      Tree_Root := Decode_Tree_Root (S);
      Success := Ok_R and then Is_Valid (S);
   end Read_Tree_Root;

   procedure Read_Block (I : Unsigned_8; B : out Sector; Success : out Boolean) is
      Ok : Boolean;
   begin
      Schild_Nvme.Read_Block (Root_A_LBA + Unsigned_64 (I), Ok);
      B := Sector (Schild_Nvme.Get_Buffer);
      Success := Ok and then Is_Valid (B);
   end Read_Block;

   procedure Write_Block (I : Unsigned_8; B : Sector; Success : out Boolean) is
      Ok : Boolean;
   begin
      Schild_Nvme.Fill_Buffer (Schild_Nvme.Block_Buf (B));
      Schild_Nvme.Write_Block (Root_A_LBA + Unsigned_64 (I), Ok);
      Success := Ok;
   end Write_Block;

   procedure Flush (Success : out Boolean) is
   begin
      Schild_Nvme.Flush_Block (Success);
   end Flush;

   procedure Commit (Tree_Root : Unsigned_8; Success : out Boolean) is
      Active : Root_Slot;
      Inact  : Root_Slot;
      LBA    : Unsigned_64;
      S      : Sector;
      Gen    : Generation;
      New_S  : Sector;
      Ok     : Boolean;
   begin
      Mount (Active, Ok);
      if not Ok then
         Success := False;
         return;
      end if;
      Inact := Inactive (Active);
      LBA := (if Active = A then Root_A_LBA else Root_B_LBA);
      Schild_Nvme.Read_Block (LBA, Ok);
      S := Sector (Schild_Nvme.Get_Buffer);
      Gen := Decode_Generation (S);
      New_S := Encode_Root (Tree_Root, Gen + 1);
      LBA := (if Inact = A then Root_A_LBA else Root_B_LBA);
      Schild_Nvme.Fill_Buffer (Schild_Nvme.Block_Buf (New_S));
      Schild_Nvme.Write_Block (LBA, Ok);
      Schild_Nvme.Flush_Block (Ok);
      Success := Ok;
   end Commit;

end Schild_Fs_Mount_Impl;
