-- Copyright (C) 2026 Aleksandr Irganov
-- SPDX-License-Identifier: GPL-2.0-only

-- Host-side executable witness ("нога 2") for the net-врезка: the proved
-- builders/checksums reproduce the C build_*_genet field layout and the RFC
-- 1071/768 checksums.  The proof lives in prove_net.gpr; this is the runtime
-- witness.  Build: gnatmake -gnat2022 net_build_oracle.adb (host gnat_native).

with Schild_Net_Build;   use Schild_Net_Build;
with Schild_Net_Checksum; use Schild_Net_Checksum;
with Schild_Net_Core;    use Schild_Net_Core;
with Interfaces;         use Interfaces;
with Ada.Text_IO;        use Ada.Text_IO;
with Ada.Command_Line;

procedure Net_Build_Oracle is
   B   : Byte_Array := (others => 0);
   Mac : Mac_Address := (0, 1, 2, 3, 4, 5);
   Src : IPv4_Address := (192, 168, 4, 2);
   Dst : IPv4_Address := (192, 168, 4, 1);
begin
   -- ARP who-has: field Post (EtherType 0x0806, op 1, sender IP at 28).
   Build_Arp (B, Mac, Src, Dst);
   if B (12) /= 16#08# or B (13) /= 16#06# or B (20) /= 16#00# or B (21) /= 16#01#
      or B (22) /= Mac (0) or B (28) /= 192 or B (38) /= 192 then
      Put_Line ("ORACLE FAIL: Build_Arp");
      Ada.Command_Line.Set_Exit_Status (1); return;
   end if;

   -- RFC 1071: the odd-tail + end-around-carry edge (the P1 KAT).
   B := (others => 0);
   B (0) := 16#00#; B (1) := 16#01#; B (2) := 16#F2#; B (3) := 16#03#;
   B (4) := 16#F4#; B (5) := 16#F5#; B (6) := 16#F6#; B (7) := 16#F7#;
   if Checksum_Inet (B, 0, 7) /= 16#220D# then
      Put_Line ("ORACLE FAIL: Checksum_Inet (RFC 1071)");
      Ada.Command_Line.Set_Exit_Status (1); return;
   end if;

   -- TCP frame: the byte-level Post (EtherType IPv4, proto 6, TCP flags).
   B := (others => 0);
   Build_Tcp_Frame (B, Mac, Mac, Src, Dst, 12345, 80, 1, 0, 16#02#);
   if B (12) /= 16#08# or B (13) /= 16#00# or B (14) /= 16#45# or B (23) /= 16#06#
      or B (34) /= 16#30# or B (47) /= 16#02# then
      Put_Line ("ORACLE FAIL: Build_Tcp_Frame");
      Ada.Command_Line.Set_Exit_Status (1); return;
   end if;

   Put_Line ("ORACLE PASS: Schild_Net_Build + Schild_Net_Checksum");
end Net_Build_Oracle;
