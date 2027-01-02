-- Copyright (C) 2026 Aleksandr Irganov
-- SPDX-License-Identifier: GPL-2.0-only

with Interfaces; use Interfaces;
with Schild_Nvme;
with Schild_Fs_Format; use Schild_Fs_Format;

package body Schild_Fs_Mount_Impl with SPARK_Mode => Off is

   Root_A_LBA : constant Unsigned_64 := 34;
   Root_B_LBA : constant Unsigned_64 := 35;

   procedure Mount (Active : out Root_Slot; Success : out Boolean) is
      A, B      : Sector;
      A_Ok, B_Ok : Boolean;
   begin
      Schild_Nvme.Read_Block (Root_A_LBA, A_Ok);
      A := Sector (Schild_Nvme.Get_Buffer);
      Schild_Nvme.Read_Block (Root_B_LBA, B_Ok);
      B := Sector (Schild_Nvme.Get_Buffer);

      if A_Ok and then B_Ok and then (Is_Valid (A) or else Is_Valid (B)) then
         Active  := Mount_Choose (A, B);
         Success := True;
      else
         Success := False;
      end if;
   end Mount;

end Schild_Fs_Mount_Impl;
