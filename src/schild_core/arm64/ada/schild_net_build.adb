-- Copyright (C) 2026 Aleksandr Irganov
-- SPDX-License-Identifier: GPL-2.0-only

package body Schild_Net_Build with SPARK_Mode => On is

   procedure Build_Arp (B : in out Byte_Array;
                        Mac : Mac_Address;
                        Src_Ip : IPv4_Address;
                        Dst_Ip : IPv4_Address) is
   begin
      --  Ethernet header: dst = broadcast, src = Mac, EtherType = ARP.
      B (0) := 16#FF#; B (1) := 16#FF#; B (2) := 16#FF#;
      B (3) := 16#FF#; B (4) := 16#FF#; B (5) := 16#FF#;
      B (6) := Mac (0); B (7) := Mac (1); B (8) := Mac (2);
      B (9) := Mac (3); B (10) := Mac (4); B (11) := Mac (5);
      B (12) := 16#08#; B (13) := 16#06#;
      --  ARP: htype 1, ptype 0x0800, hlen 6, plen 4, op request.
      B (14) := 16#00#; B (15) := 16#01#;
      B (16) := 16#08#; B (17) := 16#00#;
      B (18) := 16#06#; B (19) := 16#04#;
      B (20) := 16#00#; B (21) := 16#01#;
      B (22) := Mac (0); B (23) := Mac (1); B (24) := Mac (2);
      B (25) := Mac (3); B (26) := Mac (4); B (27) := Mac (5);
      B (28) := Src_Ip (0); B (29) := Src_Ip (1);
      B (30) := Src_Ip (2); B (31) := Src_Ip (3);
      B (32) := 16#00#; B (33) := 16#00#; B (34) := 16#00#;
      B (35) := 16#00#; B (36) := 16#00#; B (37) := 16#00#;
      B (38) := Dst_Ip (0); B (39) := Dst_Ip (1);
      B (40) := Dst_Ip (2); B (41) := Dst_Ip (3);
   end Build_Arp;

   procedure Build_Arp_Reply (B : in out Byte_Array;
                              Mac : Mac_Address;
                              Our_Ip : IPv4_Address) is
      Req_Mac : Mac_Address := (B (6), B (7), B (8), B (9), B (10), B (11));
      Req_Ip  : IPv4_Address := (B (28), B (29), B (30), B (31));
   begin
      --  dst = requester, src = ours, EtherType = ARP, op reply.
      B (0) := Req_Mac (0); B (1) := Req_Mac (1); B (2) := Req_Mac (2);
      B (3) := Req_Mac (3); B (4) := Req_Mac (4); B (5) := Req_Mac (5);
      B (6) := Mac (0); B (7) := Mac (1); B (8) := Mac (2);
      B (9) := Mac (3); B (10) := Mac (4); B (11) := Mac (5);
      B (12) := 16#08#; B (13) := 16#06#;
      B (14) := 16#00#; B (15) := 16#01#;
      B (16) := 16#08#; B (17) := 16#00#;
      B (18) := 16#06#; B (19) := 16#04#;
      B (20) := 16#00#; B (21) := 16#02#;
      B (22) := Mac (0); B (23) := Mac (1); B (24) := Mac (2);
      B (25) := Mac (3); B (26) := Mac (4); B (27) := Mac (5);
      B (28) := Our_Ip (0); B (29) := Our_Ip (1);
      B (30) := Our_Ip (2); B (31) := Our_Ip (3);
      B (32) := Req_Mac (0); B (33) := Req_Mac (1); B (34) := Req_Mac (2);
      B (35) := Req_Mac (3); B (36) := Req_Mac (4); B (37) := Req_Mac (5);
      B (38) := Req_Ip (0); B (39) := Req_Ip (1);
      B (40) := Req_Ip (2); B (41) := Req_Ip (3);
   end Build_Arp_Reply;

   procedure Build_Ipv4 (B : in out Byte_Array;
                         Total_Len : Unsigned_16;
                         Proto : Unsigned_8;
                         Src_Ip : IPv4_Address;
                         Dst_Ip : IPv4_Address) is
   begin
      B (14) := 16#45#; B (15) := 16#00#;        -- version 4, IHL 5, TOS 0
      B (16) := Unsigned_8 (Shift_Right (Total_Len, 8) and 16#FF#);
      B (17) := Unsigned_8 (Total_Len and 16#FF#);
      B (18) := 16#00#; B (19) := 16#01#;        -- identification
      B (20) := 16#00#; B (21) := 16#00#;        -- flags + fragment offset
      B (22) := 16#40#; B (23) := Proto;         -- TTL 64, protocol
      B (24) := 16#00#; B (25) := 16#00#;        -- checksum 0 (not parsed)
      B (26) := Src_Ip (0); B (27) := Src_Ip (1);
      B (28) := Src_Ip (2); B (29) := Src_Ip (3);
      B (30) := Dst_Ip (0); B (31) := Dst_Ip (1);
      B (32) := Dst_Ip (2); B (33) := Dst_Ip (3);
   end Build_Ipv4;

   procedure Build_Udp (B : in out Byte_Array;
                        Sport : Unsigned_16;
                        Dport : Unsigned_16;
                        Len : Unsigned_16) is
   begin
      B (34) := Unsigned_8 (Shift_Right (Sport, 8) and 16#FF#);
      B (35) := Unsigned_8 (Sport and 16#FF#);
      B (36) := Unsigned_8 (Shift_Right (Dport, 8) and 16#FF#);
      B (37) := Unsigned_8 (Dport and 16#FF#);
      B (38) := Unsigned_8 (Shift_Right (Len, 8) and 16#FF#);
      B (39) := Unsigned_8 (Len and 16#FF#);
      B (40) := 16#00#; B (41) := 16#00#;        -- checksum 0 (out of scope)
   end Build_Udp;

   procedure Build_Dhcp_Discover (B : in out Byte_Array; Mac : Mac_Address) is
   begin
      B (42) := 16#01#; B (43) := 16#01#; B (44) := 16#06#;  -- BOOTREQUEST/ETH/6
      B (46) := 16#12#; B (47) := 16#34#;
      B (48) := 16#56#; B (49) := 16#78#;                     -- xid
      B (52) := 16#80#;                                       -- flags = broadcast
      B (70) := Mac (0); B (71) := Mac (1); B (72) := Mac (2);
      B (73) := Mac (3); B (74) := Mac (4); B (75) := Mac (5); -- chaddr
      B (278) := 16#63#; B (279) := 16#82#;
      B (280) := 16#53#; B (281) := 16#63#;                   -- magic cookie
      B (282) := 16#35#; B (283) := 16#01#; B (284) := 16#01#; -- option 53 DISCOVER
      B (285) := 16#FF#;                                      -- end
   end Build_Dhcp_Discover;

   procedure Build_Dns_Query (B : in out Byte_Array) is
   begin
      B (42) := 16#12#; B (43) := 16#34#;                     -- ID
      B (44) := 16#01#; B (45) := 16#00#;                     -- flags: RD
      B (46) := 16#00#; B (47) := 16#01#;                     -- QDCOUNT = 1
      B (54) := 16#07#;                                       -- label len "example"
      B (55) := 16#65#; B (56) := 16#78#; B (57) := 16#61#;
      B (58) := 16#6D#; B (59) := 16#70#; B (60) := 16#6C#;
      B (61) := 16#65#;                                       -- "example"
      B (62) := 16#03#;                                       -- label len "com"
      B (63) := 16#63#; B (64) := 16#6F#; B (65) := 16#6D#;   -- "com"
      B (66) := 16#00#;                                       -- name terminator
      B (67) := 16#00#; B (68) := 16#01#;                     -- QTYPE = A
      B (69) := 16#00#; B (70) := 16#01#;                     -- QCLASS = IN
   end Build_Dns_Query;

   procedure Build_Tcp_Frame (B : in out Byte_Array;
                              Dst_Mac : Mac_Address;
                              Src_Mac : Mac_Address;
                              Src_Ip : IPv4_Address;
                              Dst_Ip : IPv4_Address;
                              Sport : Unsigned_16;
                              Dport : Unsigned_16;
                              Seq : Unsigned_32;
                              Ack : Unsigned_32;
                              Flags : Unsigned_8) is
   begin
      --  Ethernet header.
      B (0) := Dst_Mac (0); B (1) := Dst_Mac (1); B (2) := Dst_Mac (2);
      B (3) := Dst_Mac (3); B (4) := Dst_Mac (4); B (5) := Dst_Mac (5);
      B (6) := Src_Mac (0); B (7) := Src_Mac (1); B (8) := Src_Mac (2);
      B (9) := Src_Mac (3); B (10) := Src_Mac (4); B (11) := Src_Mac (5);
      B (12) := 16#08#; B (13) := 16#00#;
      --  IPv4 header at 14 (IHL 5, proto TCP, total_len 40).
      B (14) := 16#45#; B (15) := 16#00#;
      B (16) := 16#00#; B (17) := 16#28#;
      B (18) := 16#00#; B (19) := 16#01#;
      B (20) := 16#00#; B (21) := 16#00#;
      B (22) := 16#40#; B (23) := 16#06#;
      B (24) := 16#00#; B (25) := 16#00#;        -- checksum 0
      B (26) := Src_Ip (0); B (27) := Src_Ip (1);
      B (28) := Src_Ip (2); B (29) := Src_Ip (3);
      B (30) := Dst_Ip (0); B (31) := Dst_Ip (1);
      B (32) := Dst_Ip (2); B (33) := Dst_Ip (3);
      --  TCP header at 34.
      B (34) := Unsigned_8 (Shift_Right (Sport, 8) and 16#FF#);
      B (35) := Unsigned_8 (Sport and 16#FF#);
      B (36) := Unsigned_8 (Shift_Right (Dport, 8) and 16#FF#);
      B (37) := Unsigned_8 (Dport and 16#FF#);
      B (38) := Unsigned_8 (Shift_Right (Seq, 24) and 16#FF#);
      B (39) := Unsigned_8 (Shift_Right (Seq, 16) and 16#FF#);
      B (40) := Unsigned_8 (Shift_Right (Seq, 8) and 16#FF#);
      B (41) := Unsigned_8 (Seq and 16#FF#);
      B (42) := Unsigned_8 (Shift_Right (Ack, 24) and 16#FF#);
      B (43) := Unsigned_8 (Shift_Right (Ack, 16) and 16#FF#);
      B (44) := Unsigned_8 (Shift_Right (Ack, 8) and 16#FF#);
      B (45) := Unsigned_8 (Ack and 16#FF#);
      B (46) := 16#50#; B (47) := Flags;         -- data offset 5, flags
      B (48) := 16#20#; B (49) := 16#00#;        -- window 8192
      B (50) := 16#00#; B (51) := 16#00#;        -- checksum 0
      B (52) := 16#00#; B (53) := 16#00#;        -- urgent pointer 0
   end Build_Tcp_Frame;

end Schild_Net_Build;
