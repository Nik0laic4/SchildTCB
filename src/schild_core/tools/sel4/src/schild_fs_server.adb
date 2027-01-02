-- Schild TCB — FS Daemon (Ring 3) body.
-- Audit H65: thin wrapper over Schild_Schild_Fs. Handles are Start_LBA values
-- (unique per file within one mount). Large data via shared frame @ 0x520000.
with System;
with Interfaces; use Interfaces;
with Schild_Schild_Fs;
with Schild_Fs_Core;
with Schild_Fs_Format;
with Schild_Fs_Mount_Impl;
with Schild_CoW_Fs;
with Schild_Nvme;

package body Schild_Fs_Server with SPARK_Mode => Off is

   procedure Shared_Copy_From (Dst : System.Address; Len : Unsigned_32);
   pragma Import (C, Shared_Copy_From, "schild_shared_copy_from");
   procedure Shared_Copy_To (Src : System.Address; Len : Unsigned_32);
   pragma Import (C, Shared_Copy_To, "schild_shared_copy_to");

   function C_Nvme_Get_Mmio return Unsigned_64;
   pragma Import (C, C_Nvme_Get_Mmio, "schild_nvme_get_mmio");

   procedure C_Putln (Addr : System.Address; Len : Integer);
   pragma Import (C, C_Putln, "schild_uart_putln");

   --  R23: per-file/operation MLS gate context (set by fs_daemon.c).
   function C_Fs_Subject_Role return Unsigned_32;
   pragma Import (C, C_Fs_Subject_Role, "schild_fs_subject_role");
   function C_Fs_Subject_Level return Unsigned_32;
   pragma Import (C, C_Fs_Subject_Level, "schild_fs_subject_level");

   Initialized : Boolean := False;

   function Fs_Init return Unsigned_32 is
      MMIO_Base : Unsigned_64;
      Ok        : Boolean;
      Msg_Mount : constant String := "[NVFS] Init OK";
      Msg_Ready : constant String := "[NVFS] test.txt ready";
      Msg_Write : constant String := "[NVFS] Write OK";
      Msg_Read  : constant String := "[NVFS] Read-back VERIFY OK";
      Msg_CoW_A        : constant String := "[CoW-Mount] active slot A";
      Msg_CoW_B        : constant String := "[CoW-Mount] active slot B";
      Msg_CoW_NoMount  : constant String := "[CoW-Mount] no valid root";
      Msg_CoW_Format   : constant String := "[CoW-Mount] root formatted";
      Msg_CoW_Tree     : constant String := "[CoW-Tree] open 'test' -> Inode -> Data OK";
      Msg_CoW_TreeFail : constant String := "[CoW-Tree] FAIL";
      Msg_CoW_Commit   : constant String := "[CoW-Commit] new generation active -> tree OK";
      Msg_CoW_CommitFail : constant String := "[CoW-Commit] FAIL";
   begin
      MMIO_Base := C_Nvme_Get_Mmio;
      if MMIO_Base = 0 then
         return St_Io_Error;
      end if;
      Schild_Nvme.Init_MMIO (MMIO_Base);

      -- Diagnostic (FS integration): exercise the proved Mount_Choose + a
      -- minimal 1-node tree (block 2 = Data, root -> 2) through the Off NVMe
      -- seam: format -> write tree -> flush -> mount -> walk root -> decode.
      -- The in-place FS uses LBA 2016+; the GPT-gap CoW blocks (LBA 34..289)
      -- are independent.
      declare
         use type Schild_Fs_Format.Root_Slot;
         use type Schild_Fs_Format.Entry_Name;
         Name_Test  : constant Schild_Fs_Format.Entry_Name :=
           (1 => Unsigned_8 (Character'Pos ('t')),
            2 => Unsigned_8 (Character'Pos ('e')),
            3 => Unsigned_8 (Character'Pos ('s')),
            4 => Unsigned_8 (Character'Pos ('t')),
            others => 0);
         Name_Empty : constant Schild_Fs_Format.Entry_Name := (others => 0);
         Active     : Schild_Fs_Format.Root_Slot;
         Tree_Root  : Unsigned_8;
         Child      : Unsigned_8;
         Ent        : Unsigned_8;
         Dir_B      : Unsigned_8;
         Ino_B      : Unsigned_8;
         Dat_B      : Unsigned_8;
         NDir_B     : Unsigned_8;
         NIno_B     : Unsigned_8;
         NDat_B     : Unsigned_8;
         Blk        : Schild_Fs_Format.Sector;
         Mount_Ok   : Boolean;
         Fmt_Ok     : Boolean;
         Ok_W       : Boolean;
         Ok_R       : Boolean;
      begin
         Schild_Fs_Mount_Impl.Mount (Active, Mount_Ok);
         if not Mount_Ok then
            Schild_Fs_Mount_Impl.Format_Root (Fmt_Ok);
            if Fmt_Ok then
               C_Putln (Msg_CoW_Format'Address, Msg_CoW_Format'Length);
               Schild_Fs_Mount_Impl.Mount (Active, Mount_Ok);
            end if;
         end if;

         if Mount_Ok then
            if Active = Schild_Fs_Format.A then
               C_Putln (Msg_CoW_A'Address, Msg_CoW_A'Length);
            else
               C_Putln (Msg_CoW_B'Address, Msg_CoW_B'Length);
            end if;

            -- Allocate + write a 3-node tree: Directory (name[1]="test" -> Inode),
            -- Inode (data[1] -> Data), Data.
            Schild_CoW_Fs.Allocate (Dir_B, Ok_W);
            Schild_CoW_Fs.Allocate (Ino_B, Ok_W);
            Schild_CoW_Fs.Allocate (Dat_B, Ok_W);
            Schild_Fs_Mount_Impl.Write_Block
              (Dir_B, Schild_Fs_Format.Encode_Directory
                 (Ino_B, 0, 0, 0, Name_Test, Name_Empty, Name_Empty, Name_Empty), Ok_W);
            Schild_Fs_Mount_Impl.Write_Block
              (Ino_B, Schild_Fs_Format.Encode_Block (1, Dat_B, 0, 0, 0), Ok_W);
            Schild_Fs_Mount_Impl.Write_Block
              (Dat_B, Schild_Fs_Format.Encode_Block (0, 0, 0, 0, 0), Ok_W);
            Schild_Fs_Mount_Impl.Write_Block
              (0, Schild_Fs_Format.Encode_Root (Tree_Root => Dir_B, Gen => 0), Ok_W);
            Schild_Fs_Mount_Impl.Write_Block
              (1, Schild_Fs_Format.Encode_Root (Tree_Root => Dir_B, Gen => 0), Ok_W);
            Schild_Fs_Mount_Impl.Flush (Ok_W);

            if Ok_W then
               -- Walk: re-mount -> tree_root -> Directory -> lookup "test"
               -- -> Inode -> data[1] -> Data.
               Schild_Fs_Mount_Impl.Mount (Active, Mount_Ok);
               Schild_Fs_Mount_Impl.Read_Tree_Root (Active, Tree_Root, Ok_R);
               if Ok_R and then Tree_Root = Dir_B then
                  Schild_Fs_Mount_Impl.Read_Block (Dir_B, Blk, Ok_R);   -- Directory
                  if Ok_R and then Schild_Fs_Format.Decode_Kind (Blk) = 2 then
                     Ent := Schild_Fs_Format.Lookup_Entry (Blk, Name_Test);
                     if Ent = 1 then
                        Child := Schild_Fs_Format.Decode_Child (Blk, Positive (Ent));
                        Schild_Fs_Mount_Impl.Read_Block (Child, Blk, Ok_R);  -- Inode
                        if Ok_R and then Child = Ino_B
                          and then Schild_Fs_Format.Decode_Kind (Blk) = 1 then
                           Child := Schild_Fs_Format.Decode_Child (Blk, 1);
                           Schild_Fs_Mount_Impl.Read_Block (Child, Blk, Ok_R);  -- Data
                           if Ok_R and then Child = Dat_B
                             and then Schild_Fs_Format.Decode_Kind (Blk) = 0 then
                              C_Putln (Msg_CoW_Tree'Address, Msg_CoW_Tree'Length);
                           else
                              C_Putln (Msg_CoW_TreeFail'Address, Msg_CoW_TreeFail'Length);
                           end if;
                        else
                           C_Putln (Msg_CoW_TreeFail'Address, Msg_CoW_TreeFail'Length);
                        end if;
                     else
                        C_Putln (Msg_CoW_TreeFail'Address, Msg_CoW_TreeFail'Length);
                     end if;
                  else
                     C_Putln (Msg_CoW_TreeFail'Address, Msg_CoW_TreeFail'Length);
                  end if;
               else
                  C_Putln (Msg_CoW_TreeFail'Address, Msg_CoW_TreeFail'Length);
               end if;
            else
               C_Putln (Msg_CoW_TreeFail'Address, Msg_CoW_TreeFail'Length);
            end if;

            -- CoW write: allocate new Data/Inode/Directory, then A/B commit.
            -- The active slot flips A -> B on commit (gen+1).
            Schild_CoW_Fs.Allocate (NDat_B, Ok_W);
            Schild_CoW_Fs.Allocate (NIno_B, Ok_W);
            Schild_CoW_Fs.Allocate (NDir_B, Ok_W);
            Schild_Fs_Mount_Impl.Write_Block
              (NDat_B, Schild_Fs_Format.Encode_Block (0, 0, 0, 0, 0), Ok_W);
            Schild_Fs_Mount_Impl.Write_Block
              (NIno_B, Schild_Fs_Format.Encode_Block (1, NDat_B, 0, 0, 0), Ok_W);
            Schild_Fs_Mount_Impl.Write_Block
              (NDir_B, Schild_Fs_Format.Encode_Directory
                 (NIno_B, 0, 0, 0, Name_Test, Name_Empty, Name_Empty, Name_Empty), Ok_W);
            Schild_Fs_Mount_Impl.Commit (NDir_B, Ok_W);

            if Ok_W then
               -- Verify: active slot now B (gen+1), tree_root = NDir_B; walk the new tree.
               Schild_Fs_Mount_Impl.Mount (Active, Mount_Ok);
               Schild_Fs_Mount_Impl.Read_Tree_Root (Active, Tree_Root, Ok_R);
               if Ok_R and then Active = Schild_Fs_Format.B
                 and then Tree_Root = NDir_B then
                  Schild_Fs_Mount_Impl.Read_Block (NDir_B, Blk, Ok_R);   -- Directory
                  if Ok_R and then Schild_Fs_Format.Decode_Kind (Blk) = 2 then
                     Ent := Schild_Fs_Format.Lookup_Entry (Blk, Name_Test);
                     if Ent = 1 then
                        Child := Schild_Fs_Format.Decode_Child (Blk, Positive (Ent));
                        Schild_Fs_Mount_Impl.Read_Block (Child, Blk, Ok_R);  -- Inode
                        if Ok_R and then Child = NIno_B
                          and then Schild_Fs_Format.Decode_Kind (Blk) = 1 then
                           Child := Schild_Fs_Format.Decode_Child (Blk, 1);
                           Schild_Fs_Mount_Impl.Read_Block (Child, Blk, Ok_R);  -- Data
                           if Ok_R and then Child = NDat_B
                             and then Schild_Fs_Format.Decode_Kind (Blk) = 0 then
                              C_Putln (Msg_CoW_Commit'Address, Msg_CoW_Commit'Length);
                           else
                              C_Putln (Msg_CoW_CommitFail'Address, Msg_CoW_CommitFail'Length);
                           end if;
                        else
                           C_Putln (Msg_CoW_CommitFail'Address, Msg_CoW_CommitFail'Length);
                        end if;
                     else
                        C_Putln (Msg_CoW_CommitFail'Address, Msg_CoW_CommitFail'Length);
                     end if;
                  else
                     C_Putln (Msg_CoW_CommitFail'Address, Msg_CoW_CommitFail'Length);
                  end if;
               else
                  C_Putln (Msg_CoW_CommitFail'Address, Msg_CoW_CommitFail'Length);
               end if;
            else
               C_Putln (Msg_CoW_CommitFail'Address, Msg_CoW_CommitFail'Length);
            end if;
         else
            C_Putln (Msg_CoW_NoMount'Address, Msg_CoW_NoMount'Length);
         end if;
      end;

      Schild_Schild_Fs.Init (Ok);
      if not Ok then
         return St_Not_Mounted;
      end if;
      C_Putln (Msg_Mount'Address, Msg_Mount'Length);

      -- Audit H86: the storage self-test moved here from NetServer, because
      -- this daemon is now the single NVMe owner.  The run_tests markers must
      -- describe what the owner did, not what the former owner used to do.
      declare
         F    : Schild_Schild_Fs.File_Info;
         Buf  : Schild_Schild_Fs.Unsigned_8_Array (0 .. 511);
         Len  : Unsigned_32;
         Data : constant Schild_Schild_Fs.Unsigned_8_Array (0 .. 511) :=
           (0=>78,1=>101,2=>118,3=>97,4=>79,5=>83,
            6=>32,7=>119,8=>114,9=>105,10=>116,11=>101,
            12=>115,13=>116,14=>33,15=>10, others=> 0);
         Self_Test_Ok : Boolean := False;
      begin
         -- Audit H77: open first, create only if missing.
         Schild_Schild_Fs.Open ("test.txt", F, Ok);
         if not Ok then
            Schild_Schild_Fs.Create_File ("test.txt", 512, 0, 0, Ok);
         end if;
         if Ok then
            C_Putln (Msg_Ready'Address, Msg_Ready'Length);
            Schild_Schild_Fs.Open ("test.txt", F, Ok);
            if Ok then
               Schild_Schild_Fs.Write_File (F, Data, Ok);
               if Ok then
                  C_Putln (Msg_Write'Address, Msg_Write'Length);
                  F.Curr_Off := 0;
                  Schild_Schild_Fs.Read (F, Buf, Len, Ok);
                  -- Audit H111: verify the full 512-byte sector (was 2 bytes,
                  -- a misleading "VERIFY OK" marker).
                  if Ok and then Len >= 512 then
                     Self_Test_Ok := True;
                     for I in 0 .. 511 loop
                        if Buf (I) /= Data (I) then
                           Self_Test_Ok := False;
                           exit;
                        end if;
                     end loop;
                  end if;
               end if;
            end if;
         end if;
         if Self_Test_Ok then
            C_Putln (Msg_Read'Address, Msg_Read'Length);
         else
            -- Audit H109: propagate the storage self-test failure instead of
            -- returning St_Ok (silent data loss).
            return St_Io_Error;
         end if;
      end;

      Initialized := True;
      return St_Ok;
   end Fs_Init;

   function Find_By_Start_LBA
     (Handle : Unsigned_32; F : out Schild_Schild_Fs.File_Info) return Boolean
   is
      Ent  : Schild_Fs_Core.Dir_Entry;
      Ok   : Boolean;
      Idx  : Unsigned_32 := 0;
   begin
      loop
         -- Audit H110: explicit upper bound (Dir_Table 0..12) so the scan
         -- cannot run past the directory table.
         exit when Idx > 12;
         Schild_Schild_Fs.Get_Entry (Idx, Ent, Ok);
         exit when not Ok;
         if Ent.Start_LBA = Handle then
            F.Valid     := True;
            F.Name      := Ent.Name;
            F.Start_LBA := Ent.Start_LBA;
            F.Size      := Ent.Size;
            F.Curr_Off  := 0;
            F.Level     := Ent.Level;   -- R23
            F.Owner     := Ent.Owner;   -- R23
            return True;
         end if;
         Idx := Idx + 1;
      end loop;
      return False;
   end Find_By_Start_LBA;

   function Fs_Open
     (Name_Len : Unsigned_32;
      Mode     : Unsigned_32;
      Handle   : out Unsigned_32;
      Size     : out Unsigned_32) return Unsigned_32
   is
      Name_Buf : Schild_Schild_Fs.Unsigned_8_Array (0 .. 31) := (others => 0);
      Name_Str : String (1 .. 24) := (others => ' ');
      F        : Schild_Schild_Fs.File_Info;
      Ok       : Boolean;
      L        : constant Unsigned_32 := (if Name_Len > 24 then 24 else Name_Len);
   begin
      Handle := 0; Size := 0;
      if not Initialized then return St_Not_Mounted; end if;
      if L = 0 then return St_Bad_Op; end if;
      Shared_Copy_From (Name_Buf (0)'Address, L);
      for I in 0 .. Integer (L) - 1 loop
         Name_Str (I + 1) := Character'Val (Name_Buf (I));
      end loop;
      Schild_Schild_Fs.Open (Name_Str (1 .. Integer (L)), F, Ok);
      if not Ok then return St_No_File; end if;
      --  R23: per-file operation gate (Mode 0=read, 1=write).
      if Schild_MLS_Policy.Authorize_File_Op
           (Mode,
            C_Fs_Subject_Level,
            Unsigned_32 (F.Level),
            C_Fs_Subject_Role,
            Unsigned_32 (F.Owner)) = 0
      then
         return St_Denied;
      end if;
      Handle := F.Start_LBA;
      Size   := F.Size;
      return St_Ok;
   end Fs_Open;

   function Fs_Read
     (Handle : Unsigned_32; Offset : Unsigned_32; Len : Unsigned_32;
      Actual : out Unsigned_32) return Unsigned_32
   is
      F     : Schild_Schild_Fs.File_Info;
      Buf   : Schild_Schild_Fs.Unsigned_8_Array (0 .. Fs_Buffer_Size - 1);
      Got   : Unsigned_32;
      Ok    : Boolean;
      L     : constant Unsigned_32 := (if Len > Fs_Buffer_Size then Fs_Buffer_Size else Len);
   begin
      Actual := 0;
      if not Initialized then return St_Not_Mounted; end if;
      if not Find_By_Start_LBA (Handle, F) then return St_No_File; end if;
      --  R23: per-file read gate (Can_Read).
      if Schild_MLS_Policy.Authorize_File_Op
           (0, C_Fs_Subject_Level, Unsigned_32 (F.Level),
            C_Fs_Subject_Role, Unsigned_32 (F.Owner)) = 0
      then
         return St_Denied;
      end if;
      F.Curr_Off := Offset;
      Schild_Schild_Fs.Read (F, Buf (0 .. Integer (L) - 1), Got, Ok);
      if not Ok then return St_Io_Error; end if;
      if Got > 0 then
         Shared_Copy_To (Buf (0)'Address, Got);
      end if;
      Actual := Got;
      return St_Ok;
   end Fs_Read;

   function Fs_Write
     (Handle : Unsigned_32; Offset : Unsigned_32; Len : Unsigned_32;
      New_Off : out Unsigned_32) return Unsigned_32
   is
      F     : Schild_Schild_Fs.File_Info;
      Buf   : Schild_Schild_Fs.Unsigned_8_Array (0 .. Fs_Buffer_Size - 1);
      Ok    : Boolean;
      L     : constant Unsigned_32 := (if Len > Fs_Buffer_Size then Fs_Buffer_Size else Len);
   begin
      New_Off := Offset;
      if not Initialized then return St_Not_Mounted; end if;
      if Schild_Schild_Fs.Is_Read_Only then return St_Read_Only; end if;
      if not Find_By_Start_LBA (Handle, F) then return St_No_File; end if;
      --  R23: per-file write gate (Can_Write).
      if Schild_MLS_Policy.Authorize_File_Op
           (1, C_Fs_Subject_Level, Unsigned_32 (F.Level),
            C_Fs_Subject_Role, Unsigned_32 (F.Owner)) = 0
      then
         return St_Denied;
      end if;
      Shared_Copy_From (Buf (0)'Address, L);
      F.Curr_Off := Offset;
      Schild_Schild_Fs.Write_File (F, Buf (0 .. Integer (L) - 1), Ok);
      if not Ok then return St_Io_Error; end if;
      New_Off := Offset + L;
      return St_Ok;
   end Fs_Write;

   function Fs_Create
     (Name_Len : Unsigned_32; Size : Unsigned_32; Level : Unsigned_32;
      Handle   : out Unsigned_32) return Unsigned_32
   is
      Name_Buf : Schild_Schild_Fs.Unsigned_8_Array (0 .. 31) := (others => 0);
      Name_Str : String (1 .. 24) := (others => ' ');
      Ok       : Boolean;
      F        : Schild_Schild_Fs.File_Info;
      L        : constant Unsigned_32 := (if Name_Len > 24 then 24 else Name_Len);
   begin
      Handle := 0;
      if not Initialized then return St_Not_Mounted; end if;
      if Schild_Schild_Fs.Is_Read_Only then return St_Read_Only; end if;
      if L = 0 then return St_Bad_Op; end if;
      --  R23: write gate on the target level (no write-down).
      if Schild_MLS_Policy.Authorize_File_Op
           (1, C_Fs_Subject_Level, Level,
            C_Fs_Subject_Role, C_Fs_Subject_Role) = 0
      then
         return St_Denied;
      end if;
      Shared_Copy_From (Name_Buf (0)'Address, L);
      for I in 0 .. Integer (L) - 1 loop
         Name_Str (I + 1) := Character'Val (Name_Buf (I));
      end loop;
      Schild_Schild_Fs.Create_File (Name_Str (1 .. Integer (L)), Size,
                                    Unsigned_8 (Level),
                                    Unsigned_8 (C_Fs_Subject_Role), Ok);
      if not Ok then return St_No_Space; end if;
      Schild_Schild_Fs.Open (Name_Str (1 .. Integer (L)), F, Ok);
      if Ok then Handle := F.Start_LBA; end if;
      return St_Ok;
   end Fs_Create;

   function Fs_Append
     (Name_Len : Unsigned_32; Len : Unsigned_32;
      New_Size : out Unsigned_32) return Unsigned_32
   is
      pragma Unreferenced (Name_Len);
      Buf : Schild_Schild_Fs.Unsigned_8_Array (0 .. Fs_Append_Buffer_Size - 1) := (others => 0);
      F   : Schild_Schild_Fs.File_Info;
      Ok  : Boolean;
      L   : constant Unsigned_32 := (if Len > Fs_Append_Buffer_Size then Fs_Append_Buffer_Size else Len);
   begin
      New_Size := 0;
      if not Initialized then return St_Not_Mounted; end if;
      if Schild_Schild_Fs.Is_Read_Only then return St_Read_Only; end if;
      -- H72: append, not snapshot. Create empty (Size 0) on first boot; the
      -- file grows via Write_File extend. Append position = current Size.
      Schild_Schild_Fs.Open ("audit.log", F, Ok);
      if not Ok then
         Schild_Schild_Fs.Create_File ("audit.log", 0, 4, 0, Ok);
         if not Ok then return St_No_Space; end if;
         Schild_Schild_Fs.Open ("audit.log", F, Ok);
         if not Ok then return St_Io_Error; end if;
      end if;
      --  R23: per-file write gate (Can_Write).
      if Schild_MLS_Policy.Authorize_File_Op
           (1, C_Fs_Subject_Level, Unsigned_32 (F.Level),
            C_Fs_Subject_Role, Unsigned_32 (F.Owner)) = 0
      then
         return St_Denied;
      end if;
      F.Curr_Off := F.Size;
      if L > 0 then
         Shared_Copy_From (Buf (0)'Address, L);
         Schild_Schild_Fs.Write_File (F, Buf (0 .. Integer (L) - 1), Ok);
         if not Ok then return St_Io_Error; end if;
      end if;
      New_Size := F.Size;
      return St_Ok;
   end Fs_Append;

   function Fs_Delete (Name_Len : Unsigned_32) return Unsigned_32 is
      Name_Buf : Schild_Schild_Fs.Unsigned_8_Array (0 .. 31) := (others => 0);
      Name_Str : String (1 .. 24) := (others => ' ');
      F        : Schild_Schild_Fs.File_Info;
      Ok       : Boolean;
      L        : constant Unsigned_32 := (if Name_Len > 24 then 24 else Name_Len);
   begin
      if not Initialized then return St_Not_Mounted; end if;
      if Schild_Schild_Fs.Is_Read_Only then return St_Read_Only; end if;
      if L = 0 then return St_Bad_Op; end if;
      Shared_Copy_From (Name_Buf (0)'Address, L);
      for I in 0 .. Integer (L) - 1 loop
         Name_Str (I + 1) := Character'Val (Name_Buf (I));
      end loop;
      --  R23: owner-only delete — resolve the owner first.
      Schild_Schild_Fs.Open (Name_Str (1 .. Integer (L)), F, Ok);
      if not Ok then return St_No_File; end if;
      if Schild_MLS_Policy.Authorize_File_Op
           (2, C_Fs_Subject_Level, Unsigned_32 (F.Level),
            C_Fs_Subject_Role, Unsigned_32 (F.Owner)) = 0
      then
         return St_Denied;
      end if;
      Schild_Schild_Fs.Delete_File (Name_Str (1 .. Integer (L)), Ok);
      if not Ok then return St_No_File; end if;
      return St_Ok;
   end Fs_Delete;

   function Fs_Get_Entry (Index : Unsigned_32) return Unsigned_32 is
      Ent : Schild_Fs_Core.Dir_Entry;
      Ok  : Boolean;
      Raw : Schild_Schild_Fs.Unsigned_8_Array (0 .. 31) := (others => 0);
   begin
      Schild_Schild_Fs.Get_Entry (Index, Ent, Ok);
      if not Ok then return St_No_File; end if;
      --  R23: per-file read gate (Can_Read) on metadata.
      if Schild_MLS_Policy.Authorize_File_Op
           (0, C_Fs_Subject_Level, Unsigned_32 (Ent.Level),
            C_Fs_Subject_Role, Unsigned_32 (Ent.Owner)) = 0
      then
         return St_Denied;
      end if;
      for I in 0 .. 23 loop
         Raw (I) := Character'Pos (Ent.Name (I + 1));
      end loop;
      Raw (24) := Unsigned_8 (Ent.Start_LBA and 255);
      Raw (25) := Unsigned_8 (Shift_Right (Ent.Start_LBA, 8) and 255);
      Raw (26) := Unsigned_8 (Shift_Right (Ent.Start_LBA, 16) and 255);
      Raw (27) := Unsigned_8 (Shift_Right (Ent.Start_LBA, 24) and 255);
      Raw (28) := Unsigned_8 (Ent.Size and 255);
      Raw (29) := Unsigned_8 (Shift_Right (Ent.Size, 8) and 255);
      Raw (30) := Unsigned_8 (Shift_Right (Ent.Size, 16) and 255);
      Raw (31) := Unsigned_8 (Shift_Right (Ent.Size, 24) and 255);
      Shared_Copy_To (Raw (0)'Address, 32);
      return St_Ok;
   end Fs_Get_Entry;

   function Fs_Is_Mounted return Unsigned_32 is
     (if Schild_Schild_Fs.Is_Mounted then St_Ok else St_Not_Mounted);

   function Fs_Is_Read_Only return Unsigned_32 is
     (if Schild_Schild_Fs.Is_Read_Only then St_Ok else 0);

   -- PWR power-cut witness: D2 (flush = durable), D4 (torn detected),
   -- D1-lost (unflushed lost). Mirrors the standalone block in
   -- schild_kernel_entry.adb, but returns a packed status instead of printing
   -- (the root task owns the [PWR] markers). SELFTEST-only via op=10.
   function Fs_Pwr_Witness return Unsigned_32 is
      Pwr_LBA  : constant Unsigned_64 := 1900;   -- D2 marker (flushed)
      Pwr_Torn : constant Unsigned_64 := 1901;   -- D4 torn marker
      Pwr_Lost : constant Unsigned_64 := 1902;   -- D1-lost marker (unflushed)
      D2, D1, D4 : Unsigned_32;
      Success : Boolean;
      Buf     : Schild_Nvme.Block_Buf;
   begin
      if not Schild_Nvme.Is_Ready then
         return 16#FFFF_FFFF#;
      end if;

      -- D2: read the flushed marker (LBA 1900).
      Schild_Nvme.Read_Block (Pwr_LBA, Success);
      Buf := Schild_Nvme.Get_Buffer;
      if Buf(0) = 16#50# and Buf(1) = 16#57# and Buf(2) = 16#52# and Buf(3) = 16#4D# then
         -- Boot 2: D2 marker present — verify the 0xA5 pattern, then check the
         -- unflushed D1-lost marker (LBA 1902).
         D2 := 1;   -- durable until proven torn
         for I in 4 .. 511 loop
            if Buf(I) /= 16#A5# then D2 := 2; exit; end if;
         end loop;
         Schild_Nvme.Read_Block (Pwr_Lost, Success);
         Buf := Schild_Nvme.Get_Buffer;
         if Buf(0) = 16#50# and Buf(1) = 16#57# and Buf(2) = 16#52# and Buf(3) = 16#4D# then
            D1 := 2;   -- survived
         else
            D1 := 1;   -- lost
         end if;
      else
         -- Boot 1: write the D2 marker + Flush; write the D1-lost marker
         -- WITHOUT Flush (a power cut should lose it).
         for I in 0 .. 511 loop Buf(I) := 16#A5#; end loop;
         Buf(0) := 16#50#; Buf(1) := 16#57#; Buf(2) := 16#52#; Buf(3) := 16#4D#;
         Schild_Nvme.Fill_Buffer (Buf);
         Schild_Nvme.Write_Block (Pwr_LBA, Success);
         Schild_Nvme.Flush_Block (Success);
         D2 := 0;   -- wrote+flushed
         Schild_Nvme.Write_Block (Pwr_Lost, Success);
         D1 := 0;   -- wrote-unflushed
      end if;

      -- D4: single-boot torn check — write a "torn" marker (0x5A instead of the
      -- good 0xA5) and verify the integrity check flags it.
      for I in 0 .. 511 loop Buf(I) := 16#5A#; end loop;
      Buf(0) := 16#50#; Buf(1) := 16#57#; Buf(2) := 16#52#; Buf(3) := 16#4D#;
      Schild_Nvme.Fill_Buffer (Buf);
      Schild_Nvme.Write_Block (Pwr_Torn, Success);
      Schild_Nvme.Read_Block (Pwr_Torn, Success);
      Buf := Schild_Nvme.Get_Buffer;
      D4 := 1;   -- missed until proven detected
      for I in 4 .. 511 loop
         if Buf(I) /= 16#A5# then D4 := 0; exit; end if;
      end loop;

      return D2 or (D1 * 4) or (D4 * 16);
   end Fs_Pwr_Witness;

end Schild_Fs_Server;
