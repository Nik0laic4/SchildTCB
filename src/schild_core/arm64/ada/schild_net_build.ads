-- Copyright (C) 2026 Aleksandr Irganov
-- SPDX-License-Identifier: GPL-2.0-only

-- GENET SPARK extension: packet builders (P2 round-trip with Schild_Net_Core
-- parsers).  Each Build_* Post mirrors the Post of the matching Parse_* so that
-- "Build_X; Parse_X" returns the field values that were passed in.
-- Requirement: GENET-HLR-10 (SPARK-верификация протокольной логики).
--   GENET-LLR-10.4: builders + round-trip with the parsers.
with Schild_Net_Bytes;   use Schild_Net_Bytes;
with Schild_Net_Core;    use Schild_Net_Core;
with Interfaces;         use Interfaces;

package Schild_Net_Build with SPARK_Mode => On is

   --  ARP who-has request: sender = Mac, who-has Src_Ip -> Dst_Ip.  Mirrors
   --  Parse_Arp (Opcode / Sender_Mac / Sender_Ip / Target_Ip at 20..41).
   procedure Build_Arp (B : in out Byte_Array;
                        Mac : Mac_Address;
                        Src_Ip : IPv4_Address;
                        Dst_Ip : IPv4_Address)
   with Post =>
     B (20) = 16#00# and B (21) = 16#01#
     and B (22) = Mac (0) and B (23) = Mac (1) and B (24) = Mac (2)
     and B (25) = Mac (3) and B (26) = Mac (4) and B (27) = Mac (5)
     and B (28) = Src_Ip (0) and B (29) = Src_Ip (1)
     and B (30) = Src_Ip (2) and B (31) = Src_Ip (3)
     and B (38) = Dst_Ip (0) and B (39) = Dst_Ip (1)
     and B (40) = Dst_Ip (2) and B (41) = Dst_Ip (3);

   --  ARP reply to a who-has held in B (op reply, sender = Mac/Our_Ip, target
   --  = the requester captured from B'Old).  Mirrors Parse_Arp.
   procedure Build_Arp_Reply (B : in out Byte_Array;
                              Mac : Mac_Address;
                              Our_Ip : IPv4_Address)
   with Post =>
     B (20) = 16#00# and B (21) = 16#02#
     and B (22) = Mac (0) and B (23) = Mac (1) and B (24) = Mac (2)
     and B (25) = Mac (3) and B (26) = Mac (4) and B (27) = Mac (5)
     and B (28) = Our_Ip (0) and B (29) = Our_Ip (1)
     and B (30) = Our_Ip (2) and B (31) = Our_Ip (3)
     and B (38) = B'Old (28) and B (39) = B'Old (29)
     and B (40) = B'Old (30) and B (41) = B'Old (31);

   --  IPv4 header at offset 14 (20 bytes); the checksum field is zeroed (it is
   --  not parsed by Parse_Ipv4, so it is out of scope for the round-trip).
   --  Mirrors Parse_Ipv4 (Total_Len / Proto / Src / Dst).
   procedure Build_Ipv4 (B : in out Byte_Array;
                         Total_Len : Unsigned_16;
                         Proto : Unsigned_8;
                         Src_Ip : IPv4_Address;
                         Dst_Ip : IPv4_Address)
   with Post =>
     B (23) = Proto
     and B (16) = Unsigned_8 (Shift_Right (Total_Len, 8) and 16#FF#)
     and B (17) = Unsigned_8 (Total_Len and 16#FF#)
     and B (26) = Src_Ip (0) and B (27) = Src_Ip (1)
     and B (28) = Src_Ip (2) and B (29) = Src_Ip (3)
     and B (30) = Dst_Ip (0) and B (31) = Dst_Ip (1)
     and B (32) = Dst_Ip (2) and B (33) = Dst_Ip (3);

   --  UDP header at offset 34 (8 bytes).  Mirrors Parse_Udp (Sport / Dport /
   --  Len); the UDP checksum field is set to 0 (pseudo-header checksum is out
   --  of scope for this round-trip).
   procedure Build_Udp (B : in out Byte_Array;
                        Sport : Unsigned_16;
                        Dport : Unsigned_16;
                        Len : Unsigned_16)
   with Post =>
     B (34) = Unsigned_8 (Shift_Right (Sport, 8) and 16#FF#)
     and B (35) = Unsigned_8 (Sport and 16#FF#)
     and B (36) = Unsigned_8 (Shift_Right (Dport, 8) and 16#FF#)
     and B (37) = Unsigned_8 (Dport and 16#FF#)
     and B (38) = Unsigned_8 (Shift_Right (Len, 8) and 16#FF#)
     and B (39) = Unsigned_8 (Len and 16#FF#);

   --  DHCP DISCOVER payload at offset 42 (BOOTP header + DHCP options, fixed
   --  template as in build_dhcp_discover_genet).  There is no DISCOVER parser
   --  (Parse_Dhcp_Offer parses the OFFER, the opposite direction), so the Post
   --  specifies the fields the builder writes.
   procedure Build_Dhcp_Discover (B : in out Byte_Array; Mac : Mac_Address)
   with Post =>
     B (42) = 16#01# and B (43) = 16#01# and B (44) = 16#06#
     and B (46) = 16#12# and B (47) = 16#34#
     and B (48) = 16#56# and B (49) = 16#78#
     and B (52) = 16#80#
     and B (70) = Mac (0) and B (71) = Mac (1) and B (72) = Mac (2)
     and B (73) = Mac (3) and B (74) = Mac (4) and B (75) = Mac (5)
     and B (278) = 16#63# and B (279) = 16#82#
     and B (280) = 16#53# and B (281) = 16#63#
     and B (282) = 16#35# and B (283) = 16#01# and B (284) = 16#01#
     and B (285) = 16#FF#;

   --  DNS A query (fixed template "example.com" -> A IN) at offset 42, as in
   --  build_dns_query_genet.  Parse_Dns_Header parses the REPLY (opposite
   --  direction), so the Post specifies the query fields, including the fixed
   --  QNAME length/labels.
   procedure Build_Dns_Query (B : in out Byte_Array)
   with Post =>
     B (42) = 16#12# and B (43) = 16#34#
     and B (44) = 16#01# and B (45) = 16#00#
     and B (46) = 16#00# and B (47) = 16#01#
     and B (54) = 16#07#
     and B (55) = 16#65# and B (56) = 16#78# and B (57) = 16#61#
     and B (58) = 16#6D# and B (59) = 16#70# and B (60) = 16#6C#
     and B (61) = 16#65#
     and B (62) = 16#03#
     and B (63) = 16#63# and B (64) = 16#6F# and B (65) = 16#6D#
     and B (66) = 16#00#
     and B (67) = 16#00# and B (68) = 16#01#
     and B (69) = 16#00# and B (70) = 16#01#;

   --  Ethernet + IPv4 + TCP frame (no payload): Ethernet header at 0, IPv4 at
   --  14 (proto 6, IHL 5), TCP at 34 (data offset 5, window 8192, checksum 0).
   --  Mirrors Parse_Tcp (Valid: EtherType 0x0800 + proto 6; Payload_Off).
   procedure Build_Tcp_Frame (B : in out Byte_Array;
                              Dst_Mac : Mac_Address;
                              Src_Mac : Mac_Address;
                              Src_Ip : IPv4_Address;
                              Dst_Ip : IPv4_Address;
                              Sport : Unsigned_16;
                              Dport : Unsigned_16;
                              Seq : Unsigned_32;
                              Ack : Unsigned_32;
                              Flags : Unsigned_8)
   with Post =>
     B (12) = 16#08# and B (13) = 16#00#
     and B (14) = 16#45# and B (23) = 16#06#
     and B (34) = Unsigned_8 (Shift_Right (Sport, 8) and 16#FF#)
     and B (35) = Unsigned_8 (Sport and 16#FF#)
     and B (36) = Unsigned_8 (Shift_Right (Dport, 8) and 16#FF#)
     and B (37) = Unsigned_8 (Dport and 16#FF#)
     and B (38) = Unsigned_8 (Shift_Right (Seq, 24) and 16#FF#)
     and B (39) = Unsigned_8 (Shift_Right (Seq, 16) and 16#FF#)
     and B (40) = Unsigned_8 (Shift_Right (Seq, 8) and 16#FF#)
     and B (41) = Unsigned_8 (Seq and 16#FF#)
     and B (42) = Unsigned_8 (Shift_Right (Ack, 24) and 16#FF#)
     and B (43) = Unsigned_8 (Shift_Right (Ack, 16) and 16#FF#)
     and B (44) = Unsigned_8 (Shift_Right (Ack, 8) and 16#FF#)
     and B (45) = Unsigned_8 (Ack and 16#FF#)
     and B (46) = 16#50# and B (47) = Flags;

end Schild_Net_Build;
