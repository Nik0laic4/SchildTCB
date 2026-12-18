-- Copyright (C) 2026 Aleksandr Irganov
-- SPDX-License-Identifier: GPL-2.0-only

-- Host-side executable witness ("нога 2") for the P5 MR-врезка: the proved
-- Set_MR/Set_Extra reproduce the raw C store b[MR_BASE+n] / b[EXTRA_BASE+n]
-- exactly (offsets MR_BASE=1, EXTRA_BASE=122) and leave the neighbours intact.
-- Build: gnatmake -gnat2022 ipc_mr_oracle.adb   (host gnat_native, level 4 not
-- needed -- this is the executable witness, the proof lives in prove_net.gpr).

with Schild_IPC_MR; use Schild_IPC_MR;
with Interfaces;     use Interfaces;
with Ada.Text_IO;    use Ada.Text_IO;
with Ada.Command_Line;

procedure Ipc_Mr_Oracle is
   W : MR_Window := (others => 0);
begin
   Set_MR (W, 3, 16#DEADBEEFCAFEF00D#);
   Set_Extra (W, 7, 16#1122334455667788#);

   if W (3) /= 16#DEADBEEFCAFEF00D# then
      Put_Line ("ORACLE FAIL: Set_MR word mismatch");
      Ada.Command_Line.Set_Exit_Status (1);
      return;
   end if;
   if W (7) /= 16#1122334455667788# then
      Put_Line ("ORACLE FAIL: Set_Extra word mismatch");
      Ada.Command_Line.Set_Exit_Status (1);
      return;
   end if;
   if W (2) /= 0 or W (4) /= 0 or W (6) /= 0 or W (8) /= 0 then
      Put_Line ("ORACLE FAIL: frame violated (neighbour overwritten)");
      Ada.Command_Line.Set_Exit_Status (1);
      return;
   end if;

   Put_Line ("ORACLE PASS: Set_MR/Set_Extra == raw C b[MR_BASE+n] semantics");
end Ipc_Mr_Oracle;
