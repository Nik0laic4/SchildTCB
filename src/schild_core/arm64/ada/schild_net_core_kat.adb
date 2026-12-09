-- Copyright (C) 2026 Aleksandr Irganov
-- SPDX-License-Identifier: GPL-2.0-only

-- Host-side KAT: validate the SPARK parsers against synthetic frames built
-- from the known wire layout (mirrors the C parser test vectors).

with Schild_Net_Core; use Schild_Net_Core;
with Interfaces;       use Interfaces;
with Ada.Text_IO;          use Ada.Text_IO;
with Ada.Command_Line;    use Ada.Command_Line;

procedure Schild_Net_Core_KAT is
   Frame : Byte_Array := (others => 0);
   Fail  : Natural := 0;

   procedure Check (Cond : Boolean; Name : String) is
   begin
      if not Cond then
         Fail := Fail + 1;
         Put_Line ("FAIL: " & Name);
      end if;
   end Check;
begin
   -- Ethernet: EtherType IPv4 (12..13 = 0x0800).
   Frame (12) := 16#08#; Frame (13) := 16#00#;

   -- ---- DHCP OFFER ----
   Frame (23) := 16#11#;              -- proto UDP
   Frame (36) := 16#00#; Frame (37) := 16#44#;  -- dport 68
   Frame (42) := 16#02#;              -- BOOTREPLY
   Frame (58) := 192; Frame (59) := 168; Frame (60) := 4; Frame (61) := 105;
   declare
      R : Dhcp_Offer := Parse_Dhcp_Offer (Frame);
   begin
      Check (R.Valid, "DHCP Valid");
      Check (R.Yiaddr = (192, 168, 4, 105), "DHCP yiaddr");
   end;

   -- ---- DNS reply ----
   Frame (23) := 16#11#;              -- proto UDP
   Frame (34) := 16#00#; Frame (35) := 16#35#;  -- sport 53
   Frame (38) := 16#00#; Frame (39) := 16#14#;  -- UDP len 20 (plen 12)
   Frame (42) := 16#12#; Frame (43) := 16#34#;  -- ID
   Frame (44) := 16#80#;              -- QR = response
   Frame (48) := 16#00#; Frame (49) := 16#01#;  -- ANCOUNT 1
   Frame (46) := 8; Frame (47) := 6; Frame (50) := 8; Frame (51) := 47; Frame (52) := 69; Frame (53) := 1;
   declare
      H  : Dns_Header := Parse_Dns_Header (Frame);
      Ip : IPv4_Address := Extract_Dns_A (Frame, 20);  --  UDP len 20, plen 12
   begin
      Check (H.Valid, "DNS Valid");
      Check (Ip = (8, 47, 69, 1), "DNS ip");
   end;

   -- ---- TCP SYN-ACK ----
   Frame (14) := 16#45#;              -- IPv4 version 4, IHL 5 (20 bytes)
   Frame (16) := 16#00#; Frame (17) := 16#28#;  -- total len 40
   Frame (23) := 16#06#;              -- proto TCP
   Frame (34) := 16#00#; Frame (35) := 16#80#;  -- TCP sport (ignored)
   Frame (36) := 16#00#; Frame (37) := 16#01#;  -- dport
   Frame (38) := 16#00#; Frame (39) := 16#00#;  -- seq high
   Frame (40) := 16#00#; Frame (41) := 16#00#;  -- seq low
   Frame (42) := 16#00#; Frame (43) := 16#00#;  -- ack high
   Frame (44) := 16#00#; Frame (45) := 16#01#;  -- ack low = 1
   Frame (46) := 16#50#;              -- data offset 5 (20 bytes), high nibble
   Frame (47) := 16#12#;              -- flags SYN+ACK
   declare
      R : Tcp_Segment := Parse_Tcp (Frame);
   begin
      Check (R.Valid, "TCP Valid");
      Check (R.Flags = 16#12#, "TCP flags SYN+ACK");
      Check (R.Seq = (16#00#, 16#00#, 16#00#, 16#00#), "TCP seq bytes");
      Check (R.Ack = (16#00#, 16#00#, 16#00#, 16#01#), "TCP ack bytes");
   end;

   if Fail = 0 then
      Put_Line ("ALL KAT PASS");
   else
      Put_Line ("KAT FAILURES:" & Fail'Image);
      Ada.Command_Line.Set_Exit_Status (1);
   end if;
end Schild_Net_Core_KAT;
