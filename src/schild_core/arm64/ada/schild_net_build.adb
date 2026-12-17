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

end Schild_Net_Build;
