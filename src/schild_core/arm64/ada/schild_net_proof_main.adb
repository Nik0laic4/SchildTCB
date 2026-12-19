-- Copyright (C) 2026 Aleksandr Irganov
-- SPDX-License-Identifier: GPL-2.0-only

-- GENET proof extension, Phase 0: proof driver.  Withs the new packages and
-- calls their functions with satisfied Pre so gnatprove pulls them into the
-- Level-4 closure (the parsers are already proved; this adds the new units).
with Schild_Net_Bytes; use Schild_Net_Bytes;
with Schild_Net_Core;  use Schild_Net_Core;
with Interfaces;       use Interfaces;
with Schild_Net_Checksum; use Schild_Net_Checksum;
with Schild_Net_Frame;    use Schild_Net_Frame;
with Schild_Net_Build;    use Schild_Net_Build;
with Schild_IPC_MR;      use Schild_IPC_MR;
with Schild_Boot_Math;   use Schild_Boot_Math;

procedure Schild_Net_Proof_Main with SPARK_Mode => On is
   B : Byte_Array := (others => 0);
begin
   B (0) := 16#01#; B (1) := 16#02#;
   pragma Assert (U16_Of (B, 0) = 16#0102#);
   B (0) := 16#01#; B (1) := 16#02#; B (2) := 16#03#; B (3) := 16#04#;
   pragma Assert (U32_Of (B, 0) = 16#01020304#);
   Put_U16 (B, 0, 16#0102#);
   pragma Assert (B (0) = 16#01# and B (1) = 16#02#);
   declare
      I : IPv4_Header := Parse_Ipv4 (B, B'Length);
   begin
      pragma Assert (I.Proto = B (23));
   end;
   declare
      Cs : Unsigned_16 := Ipv4_Header_Checksum (B);
   begin
      pragma Assert (Cs = Checksum (B, 0, 10));
   end;
   declare
      --  GENET-HLR-14 KAT: known-good 20-byte IPv4 header (total_len 20, ICMP,
      --  src 10.0.2.15, dst 10.0.2.2) whose stored header checksum is 0x62D8,
      --  so the RFC 1071 internet checksum over the whole header is zero
      --  (mirrors proto_test.c:test_checksum -> csum16(header) == 0).
      H : Byte_Array := (others => 0);
   begin
      H (0)  := 16#45#; H (1)  := 16#00#; H (2)  := 16#00#; H (3)  := 16#14#;
      H (4)  := 16#00#; H (5)  := 16#01#; H (6)  := 16#00#; H (7)  := 16#00#;
      H (8)  := 16#40#; H (9)  := 16#01#; H (10) := 16#62#; H (11) := 16#D8#;
      H (12) := 16#0A#; H (13) := 16#00#; H (14) := 16#02#; H (15) := 16#0F#;
      H (16) := 16#0A#; H (17) := 16#00#; H (18) := 16#02#; H (19) := 16#02#;
      --  Unfold the ghost sum one word at a time so each VC stays small.
      pragma Assert (Inet_Sum_Spec (H, 18, 2)  = 16#0202#);
      pragma Assert (Inet_Sum_Spec (H, 16, 4)  = 16#0C02#);
      pragma Assert (Inet_Sum_Spec (H, 14, 6)  = 16#0E11#);
      pragma Assert (Inet_Sum_Spec (H, 12, 8)  = 16#1811#);
      pragma Assert (Inet_Sum_Spec (H, 10, 10) = 16#7AE9#);
      pragma Assert (Inet_Sum_Spec (H, 8, 12)  = 16#BAEA#);
      pragma Assert (Inet_Sum_Spec (H, 6, 14)  = 16#BAEA#);
      pragma Assert (Inet_Sum_Spec (H, 4, 16)  = 16#BAEB#);
      pragma Assert (Inet_Sum_Spec (H, 2, 18)  = 16#BAFF#);
      pragma Assert (Inet_Sum_Spec (H, 0, 20)  = 16#FFFF#);
      pragma Assert (Checksum_Inet (H, 0, 19) = 0);
   end;
   declare
      --  GENET-HLR-14 edge-case KAT: odd trailing byte and the end-around
      --  carry of the fold (the two classic divergence spots vs the C oracle).
      O : Byte_Array := (others => 0);
   begin
      O (0) := 16#01#; O (1) := 16#02#; O (2) := 16#03#;
      pragma Assert (Checksum_Inet (O, 0, 2) = 16#FBFD#);  -- odd tail: 0x0102 + 0x0300
      O (0) := 16#FF#; O (1) := 16#FF#; O (2) := 16#FF#; O (3) := 16#FF#;
      pragma Assert (Checksum_Inet (O, 0, 3) = 16#0000#);  -- carry: sum 0x1FFFE folds to 0xFFFF
   end;
   declare
      --  GENET-LLR-10.2 KAT: broadcast / multicast / unicast classification.
      Bc : Mac_Address := (others => 16#FF#);                       -- FF:FF:FF:FF:FF:FF
      Mc : Mac_Address := (0 => 16#01#, others => 16#00#);          -- 01:00:00:00:00:00
      Uc : Mac_Address := (0 => 16#52#, 1 => 16#54#, 2 => 16#00#,
                           3 => 16#12#, 4 => 16#34#, 5 => 16#56#);  -- 52:54:00:12:34:56
   begin
      pragma Assert (Is_Broadcast (Bc));
      pragma Assert (not Is_Broadcast (Uc));
      pragma Assert (Is_Multicast (Mc));
      pragma Assert (not Is_Multicast (Bc));   -- broadcast is not multicast
      pragma Assert (not Is_Multicast (Uc));   -- unicast: group bit clear
      B (12) := 16#08#; B (13) := 16#00#;
      pragma Assert (Ether_Type (B, B'Length) = 16#0800#);
   end;
   declare
      --  GENET-LLR-10.3 KAT: "A\r\n\r\nB" -> CRLFCRLF at 1..4, body at 5.
      H : Byte_Array := (others => 0);
   begin
      H (0) := 16#41#; H (1) := 16#0D#; H (2) := 16#0A#;
      H (3) := 16#0D#; H (4) := 16#0A#; H (5) := 16#42#;
      pragma Assert (Find_Http_Body_End (H, 0, 6) = 5);
      --  Scanning only bytes 2..6 skips the CRLFCRLF -> not found.
      pragma Assert (Find_Http_Body_End (H, 2, 6) = 0);
   end;
   declare
      --  GENET-LLR-10.4 round-trip: ARP who-has then ARP reply.
      Mac    : Mac_Address := (0 => 16#52#, 1 => 16#54#, 2 => 16#00#,
                               3 => 16#12#, 4 => 16#34#, 5 => 16#56#);
      Req_Ip : IPv4_Address := (16#C0#, 16#A8#, 16#04#, 16#02#);   -- 192.168.4.2
      Resp_Ip : IPv4_Address := (16#C0#, 16#A8#, 16#04#, 16#01#);  -- 192.168.4.1
      A : Arp_Frame;
   begin
      Build_Arp (B, Mac, Req_Ip, Resp_Ip);      -- who-has Req_Ip -> Resp_Ip
      A := Parse_Arp (B, B'Length);
      pragma Assert (A.Opcode = (16#00#, 16#01#));
      pragma Assert (A.Sender_Mac = Mac);
      pragma Assert (A.Sender_Ip = Req_Ip);
      pragma Assert (A.Target_Ip = Resp_Ip);
      Build_Arp_Reply (B, Mac, Resp_Ip);        -- reply: target = requester
      A := Parse_Arp (B, B'Length);
      pragma Assert (A.Opcode = (16#00#, 16#02#));
      pragma Assert (A.Sender_Mac = Mac);
      pragma Assert (A.Sender_Ip = Resp_Ip);
      pragma Assert (A.Target_Ip = Req_Ip);
   end;
   declare
      --  GENET-LLR-10.4 round-trip: IPv4 header.
      Src_Ip : IPv4_Address := (16#C0#, 16#A8#, 16#04#, 16#02#);
      Dst_Ip : IPv4_Address := (16#C0#, 16#A8#, 16#04#, 16#01#);
      I : IPv4_Header;
   begin
      Build_Ipv4 (B, 16#0014#, 16#01#, Src_Ip, Dst_Ip);
      I := Parse_Ipv4 (B, B'Length);
      pragma Assert (I.Proto = 16#01#);
      pragma Assert (I.Total_Len = (16#00#, 16#14#));
      pragma Assert (I.Src = Src_Ip);
      pragma Assert (I.Dst = Dst_Ip);
   end;
   declare
      --  GENET-LLR-10.4 round-trip: UDP header.
      U : Udp_Header;
   begin
      Build_Udp (B, 16#0044#, 16#0043#, 16#0108#);
      U := Parse_Udp (B, B'Length);
      pragma Assert (U.Sport = (16#00#, 16#44#));
      pragma Assert (U.Dport = (16#00#, 16#43#));
      pragma Assert (U.Len = (16#01#, 16#08#));
   end;
   declare
      --  GENET-LLR-10.4 KAT: DHCP DISCOVER fields (no DISCOVER parser).
      Mac : Mac_Address := (0 => 16#52#, 1 => 16#54#, 2 => 16#00#,
                            3 => 16#12#, 4 => 16#34#, 5 => 16#56#);
   begin
      Build_Dhcp_Discover (B, Mac);
      pragma Assert (B (42) = 16#01#);                       -- op BOOTREQUEST
      pragma Assert (B (46) = 16#12# and B (47) = 16#34#);
      pragma Assert (B (48) = 16#56# and B (49) = 16#78#);   -- xid
      pragma Assert (B (52) = 16#80#);                       -- flags broadcast
      pragma Assert (B (70) = Mac (0) and B (71) = Mac (1));
      pragma Assert (B (74) = Mac (4) and B (75) = Mac (5)); -- chaddr
      pragma Assert (B (278) = 16#63# and B (281) = 16#63#); -- cookie
      pragma Assert (B (282) = 16#35# and B (284) = 16#01#); -- option 53 DISCOVER
      pragma Assert (B (285) = 16#FF#);                      -- end
   end;
   declare
      --  GENET-LLR-10.4 KAT: DNS query fixed template (no QUERY parser).
   begin
      Build_Dns_Query (B);
      pragma Assert (B (42) = 16#12# and B (43) = 16#34#);   -- ID
      pragma Assert (B (44) = 16#01# and B (45) = 16#00#);   -- flags RD
      pragma Assert (B (47) = 16#01#);                       -- QDCOUNT = 1
      pragma Assert (B (54) = 16#07#);                       -- QNAME len "example"
      pragma Assert (B (55) = 16#65# and B (61) = 16#65#);   -- "e...e"
      pragma Assert (B (62) = 16#03# and B (66) = 16#00#);   -- "com" + terminator
      pragma Assert (B (67) = 16#00# and B (68) = 16#01#);   -- QTYPE A
      pragma Assert (B (69) = 16#00# and B (70) = 16#01#);   -- QCLASS IN
   end;
   declare
      --  GENET-LLR-10.4 round-trip: Ethernet + IPv4 + TCP frame.
      Dst_Mac : Mac_Address := (others => 16#FF#);
      Src_Mac : Mac_Address := (0 => 16#52#, 1 => 16#54#, 2 => 16#00#,
                                3 => 16#12#, 4 => 16#34#, 5 => 16#56#);
      Src_Ip : IPv4_Address := (16#C0#, 16#A8#, 16#04#, 16#02#);
      Dst_Ip : IPv4_Address := (16#C0#, 16#A8#, 16#04#, 16#01#);
      T : Tcp_Segment;
   begin
      Build_Tcp_Frame (B, Dst_Mac, Src_Mac, Src_Ip, Dst_Ip,
                       16#1234#, 16#0050#, 16#12345678#, 16#9ABCDEF0#, 16#10#);
      T := Parse_Tcp (B, B'Length);
      pragma Assert (T.Valid);
      pragma Assert (T.Payload_Off in 14 .. 134);
      pragma Assert (B (34) = 16#12# and B (35) = 16#34#);   -- sport
      pragma Assert (B (36) = 16#00# and B (37) = 16#50#);   -- dport
      pragma Assert (B (38) = 16#12# and B (39) = 16#34#);   -- seq
      pragma Assert (B (46) = 16#50# and B (47) = 16#10#);   -- doff + ACK
   end;
   declare
      --  GENET-HLR-14 KAT: UDP pseudo-header checksum (src 192.168.4.2,
      --  dst 192.168.4.1, proto 17, 8-byte UDP header sport 0x1234 dport 0x0050
      --  len 8, checksum 0) -> 0x6406.
      Src_Ip : IPv4_Address := (16#C0#, 16#A8#, 16#04#, 16#02#);
      Dst_Ip : IPv4_Address := (16#C0#, 16#A8#, 16#04#, 16#01#);
      P : Byte_Array := (others => 0);
   begin
      P (0) := 16#12#; P (1) := 16#34#; P (2) := 16#00#; P (3) := 16#50#;
      P (4) := 16#00#; P (5) := 16#08#; P (6) := 16#00#; P (7) := 16#00#;
      pragma Assert (Inet_Sum_Spec (P, 6, 2) = 16#0000#);
      pragma Assert (Inet_Sum_Spec (P, 4, 4) = 16#0008#);
      pragma Assert (Inet_Sum_Spec (P, 2, 6) = 16#0058#);
      pragma Assert (Inet_Sum_Spec (P, 0, 8) = 16#128C#);
      pragma Assert (Checksum_Pseudo (Src_Ip, Dst_Ip, 16#11#, P, 0, 7) = 16#6406#);
   end;
   declare
      --  GENET-LLR-10.5 KAT: message-register window.  Set_MR writes word N and
      --  leaves every other word untouched (frame), checked against the all-zero
      --  window; mirrors schild_sel4_ipc.c set_mr / sel4_mmio.c set_mr.
      W : MR_Window := (others => 0);
   begin
      Set_MR (W, 0, 16#0102_0304_0506_0708#);
      pragma Assert (W (0) = 16#0102_0304_0506_0708#);
      pragma Assert ((for all I in MR_Index => (if I /= 0 then W (I) = 0)));

      Set_MR (W, 31, 16#0F0E_0D0C_0B0A_0908#);
      pragma Assert (W (31) = 16#0F0E_0D0C_0B0A_0908#);
      pragma Assert (W (0) = 16#0102_0304_0506_0708#);
      pragma Assert (W (1) = 0);
   end;
   declare
      --  GENET-LLR-10.5 KAT: extra-capability window.  Set_Extra writes word N
      --  and leaves the rest intact; mirrors set_ec / set_cap (offset 122+N).
      W : MR_Window := (others => 0);
   begin
      Set_Extra (W, 7, 16#DEAD_BEEF_CAFE_F00D#);
      pragma Assert (W (7) = 16#DEAD_BEEF_CAFE_F00D#);
      pragma Assert ((for all I in MR_Index => (if I /= 7 then W (I) = 0)));

      Set_Extra (W, 31, 16#FFFF_FFFF_FFFF_FFFF#);
      pragma Assert (W (31) = 16#FFFF_FFFF_FFFF_FFFF#);
      pragma Assert (W (7) = 16#DEAD_BEEF_CAFE_F00D#);
      pragma Assert (W (6) = 0 and W (8) = 0);
   end;
   declare
      --  BOOT-HLR-7 KAT: loader arithmetic (align_up / size_to_bits).
   begin
      pragma Assert (Align_Up (16#1234#, 16#1000#) = 16#2000#);
      pragma Assert (Align_Up (16#2000#, 16#1000#) = 16#2000#);
      pragma Assert (Pow2 (12) = 4096);
      pragma Assert (Size_To_Bits (4096) = 12);
      pragma Assert (Size_To_Bits (0) = 0);
      pragma Assert (Size_To_Bits (1) = 0);
   end;
end Schild_Net_Proof_Main;
