-- Copyright (C) 2026 Aleksandr Irganov
-- SPDX-License-Identifier: GPL-2.0-only

with Schild_Fs_Format; use Schild_Fs_Format;
with Schild_Fs_Mount_Impl;

package body Schild_CoW_Fs with SPARK_Mode => Off is

   Next_Free : Unsigned_8 := 2;   -- blocks 0/1 are the root slots A/B

   procedure Allocate (Block : out Unsigned_8; Success : out Boolean) is
   begin
      if Next_Free = 0 then       -- wrapped past 255: block space exhausted
         Block := 0;
         Success := False;
      else
         Block := Next_Free;
         Next_Free := Next_Free + 1;
         Success := True;
      end if;
   end Allocate;

   procedure Open (Name : Entry_Name; Handle : out Unsigned_8; Success : out Boolean) is
      Active    : Root_Slot;
      Tree_Root : Unsigned_8;
      Dir       : Sector;
      Ent       : Unsigned_8;
      Ok        : Boolean;
   begin
      Handle := 0;
      Schild_Fs_Mount_Impl.Read_Tree_Root (Active, Tree_Root, Ok);
      if not Ok then
         Success := False;
         return;
      end if;
      Schild_Fs_Mount_Impl.Read_Block (Tree_Root, Dir, Ok);
      if not Ok or else Decode_Kind (Dir) /= 2 then
         Success := False;
         return;
      end if;
      Ent := Lookup_Entry (Dir, Name);
      if Ent = 0 then
         Success := False;
      else
         Handle := Ent;
         Success := True;
      end if;
   end Open;

   procedure Create (Name : Entry_Name; Handle : out Unsigned_8; Success : out Boolean) is
      Active    : Root_Slot;
      Tree_Root : Unsigned_8;
      Dir       : Sector;
      C         : array (1 .. 4) of Unsigned_8;
      N         : array (1 .. 4) of Entry_Name;
      Free      : Unsigned_8 := 0;
      Ino_B     : Unsigned_8;
      Dat_B     : Unsigned_8;
      NewDir_B  : Unsigned_8;
      Ok        : Boolean;
   begin
      Handle := 0;
      -- 1. Read the current directory.
      Schild_Fs_Mount_Impl.Read_Tree_Root (Active, Tree_Root, Ok);
      if not Ok then
         Success := False;
         return;
      end if;
      Schild_Fs_Mount_Impl.Read_Block (Tree_Root, Dir, Ok);
      if not Ok or else Decode_Kind (Dir) /= 2 then
         Success := False;
         return;
      end if;
      -- 2. Decode the 4 entries.
      for J in 1 .. 4 loop
         C (J) := Decode_Child (Dir, J);
         N (J) := Decode_Name (Dir, J);
      end loop;
      -- 3. Find a free entry.
      for J in 1 .. 4 loop
         if Is_Empty_Name (N (J)) then
            Free := Unsigned_8 (J);
            exit;
         end if;
      end loop;
      if Free = 0 then
         Success := False;   -- directory full
         return;
      end if;
      -- 4. Allocate the new blocks.
      Allocate (Dat_B, Ok);
      if Ok then
         Allocate (Ino_B, Ok);
      end if;
      if Ok then
         Allocate (NewDir_B, Ok);
      end if;
      if not Ok then
         Success := False;
         return;
      end if;
      -- 5. Write the (empty) data block.
      Schild_Fs_Mount_Impl.Write_Block (Dat_B, Encode_Block (0, 0, 0, 0, 0), Ok);
      -- 6. Write the inode block (data[1] -> Dat_B).
      Schild_Fs_Mount_Impl.Write_Block (Ino_B, Encode_Block (1, Dat_B, 0, 0, 0), Ok);
      -- 7. Place the new entry in the free slot.
      C (Positive (Free)) := Ino_B;
      N (Positive (Free)) := Name;
      -- 8. Write the new directory (copy-on-write).
      Schild_Fs_Mount_Impl.Write_Block
        (NewDir_B, Encode_Directory (C (1), C (2), C (3), C (4),
                                     N (1), N (2), N (3), N (4)), Ok);
      -- 9. Commit the new root.
      Schild_Fs_Mount_Impl.Commit (NewDir_B, Ok);
      if Ok then
         Handle := Free;
         Success := True;
      else
         Success := False;
      end if;
   end Create;

   procedure Read (Handle : Unsigned_8; Data : out Data_Payload; Success : out Boolean) is
      Active    : Root_Slot;
      Tree_Root : Unsigned_8;
      Dir, Ino, Dat : Sector;
      Ino_B, Dat_B : Unsigned_8;
      Ok        : Boolean;
   begin
      Schild_Fs_Mount_Impl.Read_Tree_Root (Active, Tree_Root, Ok);
      if not Ok then
         Success := False;
         return;
      end if;
      Schild_Fs_Mount_Impl.Read_Block (Tree_Root, Dir, Ok);
      if not Ok or else Decode_Kind (Dir) /= 2 then
         Success := False;
         return;
      end if;
      if Handle = 0 or else Handle > 4 then
         Success := False;
         return;
      end if;
      Ino_B := Decode_Child (Dir, Positive (Handle));
      Schild_Fs_Mount_Impl.Read_Block (Ino_B, Ino, Ok);
      if not Ok or else Decode_Kind (Ino) /= 1 then
         Success := False;
         return;
      end if;
      Dat_B := Decode_Child (Ino, 1);
      Schild_Fs_Mount_Impl.Read_Block (Dat_B, Dat, Ok);
      if not Ok or else Decode_Kind (Dat) /= 0 then
         Success := False;
         return;
      end if;
      Data := Decode_Data (Dat);
      Success := True;
   end Read;

   procedure Write (Handle : Unsigned_8; Data : Data_Payload; Success : out Boolean) is
      Active    : Root_Slot;
      Tree_Root : Unsigned_8;
      Dir, Ino  : Sector;
      C         : array (1 .. 4) of Unsigned_8;
      N         : array (1 .. 4) of Entry_Name;
      Ino_B     : Unsigned_8;
      NewDat_B  : Unsigned_8;
      NewIno_B  : Unsigned_8;
      NewDir_B  : Unsigned_8;
      Ok        : Boolean;
   begin
      -- Read the current directory + the file's inode.
      Schild_Fs_Mount_Impl.Read_Tree_Root (Active, Tree_Root, Ok);
      if not Ok then
         Success := False;
         return;
      end if;
      Schild_Fs_Mount_Impl.Read_Block (Tree_Root, Dir, Ok);
      if not Ok or else Decode_Kind (Dir) /= 2 then
         Success := False;
         return;
      end if;
      if Handle = 0 or else Handle > 4 then
         Success := False;
         return;
      end if;
      Ino_B := Decode_Child (Dir, Positive (Handle));
      Schild_Fs_Mount_Impl.Read_Block (Ino_B, Ino, Ok);
      if not Ok or else Decode_Kind (Ino) /= 1 then
         Success := False;
         return;
      end if;
      -- Decode the 4 directory entries.
      for J in 1 .. 4 loop
         C (J) := Decode_Child (Dir, J);
         N (J) := Decode_Name (Dir, J);
      end loop;
      -- Allocate the new blocks.
      Allocate (NewDat_B, Ok);
      if Ok then
         Allocate (NewIno_B, Ok);
      end if;
      if Ok then
         Allocate (NewDir_B, Ok);
      end if;
      if not Ok then
         Success := False;
         return;
      end if;
      -- Write the new data block, inode, and directory.
      Schild_Fs_Mount_Impl.Write_Block (NewDat_B, Encode_Data_Block (Data), Ok);
      Schild_Fs_Mount_Impl.Write_Block (NewIno_B, Encode_Block (1, NewDat_B, 0, 0, 0), Ok);
      C (Positive (Handle)) := NewIno_B;
      Schild_Fs_Mount_Impl.Write_Block
        (NewDir_B, Encode_Directory (C (1), C (2), C (3), C (4),
                                     N (1), N (2), N (3), N (4)), Ok);
      -- Commit the new root.
      Schild_Fs_Mount_Impl.Commit (NewDir_B, Ok);
      Success := Ok;
   end Write;

end Schild_CoW_Fs;
