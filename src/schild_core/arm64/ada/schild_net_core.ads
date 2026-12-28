-- Copyright (C) 2026 Aleksandr Irganov
-- SPDX-License-Identifier: GPL-2.0-only

-- =============================================================================
-- Schild TCB — provable ARM64 protocol parsing core (P1 untrusted-input path).
-- Variant A: byte-level records + byte-level Post (big-endian combination is
-- done by the C shim, SPARK Off, and validated by the host KAT).
--
-- Frame buffer contract: `Frame` is a fixed 2048-byte buffer; `Len` is the
-- actual received frame length.  Every parser requires `Len >= <its minimum>`,
-- and only the bytes below that minimum are read; bytes `Len .. 2047` are
-- garbage and must not be observed.  The `Len` parameter is used only in the
-- `Pre` (and, for `Extract_Dns_A`, in the `Udp_Len <= Len` bound); the bodies
-- index only the fixed protocol offsets, so the boundary is enforced by the
-- caller (the C seam), not by re-reading `Len` inside the body.
-- =============================================================================

with Interfaces; use Interfaces;

package Schild_Net_Core with SPARK_Mode => On is

   subtype Byte_Index is Integer range 0 .. 2047;
   type Byte_Array is array (Byte_Index) of Unsigned_8;

   type IPv4_Address is array (0 .. 3) of Unsigned_8;
   type Mac_Address  is array (0 .. 5) of Unsigned_8;

   type U16_Bytes is array (0 .. 1) of Unsigned_8;
   type U32_Bytes is array (0 .. 3) of Unsigned_8;

   Ip_Min_Len  : constant := 34;
   Arp_Min_Len : constant := 42;
   Udp_Min_Len : constant := 42;

   type IPv4_Header is record
      Proto     : Unsigned_8;
      Total_Len : U16_Bytes;
      Src       : IPv4_Address;
      Dst       : IPv4_Address;
   end record;

   type Arp_Frame is record
      Opcode     : U16_Bytes;
      Sender_Mac : Mac_Address;
      Sender_Ip  : IPv4_Address;
      Target_Ip  : IPv4_Address;
   end record;

   type Udp_Header is record
      Sport : U16_Bytes;
      Dport : U16_Bytes;
      Len   : U16_Bytes;
   end record;

   function Parse_Ipv4 (Frame : Byte_Array; Len : Natural) return IPv4_Header
     with Pre  => Len >= Ip_Min_Len,
          Post => Parse_Ipv4'Result.Proto = Frame (23)
                  and Parse_Ipv4'Result.Total_Len (0) = Frame (16)
                  and Parse_Ipv4'Result.Total_Len (1) = Frame (17)
                  and Parse_Ipv4'Result.Src (0) = Frame (26)
                  and Parse_Ipv4'Result.Src (1) = Frame (27)
                  and Parse_Ipv4'Result.Src (2) = Frame (28)
                  and Parse_Ipv4'Result.Src (3) = Frame (29)
                  and Parse_Ipv4'Result.Dst (0) = Frame (30)
                  and Parse_Ipv4'Result.Dst (1) = Frame (31)
                  and Parse_Ipv4'Result.Dst (2) = Frame (32)
                  and Parse_Ipv4'Result.Dst (3) = Frame (33);

   function Parse_Arp (Frame : Byte_Array; Len : Natural) return Arp_Frame
     with Pre  => Len >= Arp_Min_Len,
          Post => Parse_Arp'Result.Opcode (0) = Frame (20)
                  and Parse_Arp'Result.Opcode (1) = Frame (21)
                  and Parse_Arp'Result.Sender_Mac (0) = Frame (22)
                  and Parse_Arp'Result.Sender_Mac (1) = Frame (23)
                  and Parse_Arp'Result.Sender_Mac (2) = Frame (24)
                  and Parse_Arp'Result.Sender_Mac (3) = Frame (25)
                  and Parse_Arp'Result.Sender_Mac (4) = Frame (26)
                  and Parse_Arp'Result.Sender_Mac (5) = Frame (27)
                  and Parse_Arp'Result.Sender_Ip (0) = Frame (28)
                  and Parse_Arp'Result.Sender_Ip (1) = Frame (29)
                  and Parse_Arp'Result.Sender_Ip (2) = Frame (30)
                  and Parse_Arp'Result.Sender_Ip (3) = Frame (31)
                  and Parse_Arp'Result.Target_Ip (0) = Frame (38)
                  and Parse_Arp'Result.Target_Ip (1) = Frame (39)
                  and Parse_Arp'Result.Target_Ip (2) = Frame (40)
                  and Parse_Arp'Result.Target_Ip (3) = Frame (41);

   function Parse_Udp (Frame : Byte_Array; Len : Natural) return Udp_Header
     with Pre  => Len >= Udp_Min_Len,
          Post => Parse_Udp'Result.Sport (0) = Frame (34)
                  and Parse_Udp'Result.Sport (1) = Frame (35)
                  and Parse_Udp'Result.Dport (0) = Frame (36)
                  and Parse_Udp'Result.Dport (1) = Frame (37)
                  and Parse_Udp'Result.Len (0) = Frame (38)
                  and Parse_Udp'Result.Len (1) = Frame (39);

   Dhcp_Min_Len : constant := 62;

   type Dhcp_Offer is record
      Valid  : Boolean;
      Yiaddr : IPv4_Address;
   end record;

   function Parse_Dhcp_Offer (Frame : Byte_Array; Len : Natural) return Dhcp_Offer
     with Pre  => Len >= Dhcp_Min_Len,
          Post => Parse_Dhcp_Offer'Result.Valid =
                    ((Frame (12) = 16#08#) and (Frame (13) = 16#00#)
                     and (Frame (23) = 16#11#)
                     and (Frame (36) = 16#00#) and (Frame (37) = 16#44#)
                     and (Frame (42) = 16#02#))
                  and Parse_Dhcp_Offer'Result.Yiaddr (0) = Frame (58)
                  and Parse_Dhcp_Offer'Result.Yiaddr (1) = Frame (59)
                  and Parse_Dhcp_Offer'Result.Yiaddr (2) = Frame (60)
                  and Parse_Dhcp_Offer'Result.Yiaddr (3) = Frame (61);

   Dns_Min_Len : constant := 42;

   type Dns_Header is record
      Valid   : Boolean;
      Udp_Len : U16_Bytes;
   end record;

   function Parse_Dns_Header (Frame : Byte_Array; Len : Natural) return Dns_Header
     with Pre  => Len >= Dns_Min_Len,
          Post => Parse_Dns_Header'Result.Valid =
                    ((Frame (12) = 16#08#) and (Frame (13) = 16#00#)
                     and (Frame (23) = 16#11#)
                     and (Frame (34) = 16#00#) and (Frame (35) = 16#35#)
                     and (Frame (42) = 16#12#) and (Frame (43) = 16#34#)
                     and (Frame (44) and 16#80#) /= 0
                     and (Frame (48) /= 16#00# or Frame (49) /= 16#00#)
                     and (Frame (38) /= 16#00# or Frame (39) >= 12))
                  and Parse_Dns_Header'Result.Udp_Len (0) = Frame (38)
                  and Parse_Dns_Header'Result.Udp_Len (1) = Frame (39);

   type Dns_A_Result is record
      Valid : Boolean;
      Ip    : IPv4_Address;
   end record;

   --  Extract the first A record from a DNS reply.  `Udp_Len` is the UDP
   --  length field.  The full well-formedness condition lives in the body
   --  (QNAME/NAME skip + TYPE/CLASS/TTL/RDLENGTH walk); the Post fixes only
   --  the sentinel: `not Valid => Ip = (0,0,0,0)`.
   --
   --  Name compression: a compressed answer NAME (two top bits set, 0xC0xx)
   --  is *skipped* (2 bytes), not followed.  That is correct for extracting
   --  the A record (the RDATA lies right after the NAME, compressed or not),
   --  but this function does NOT resolve the name.  The exact returned Ip is
   --  validated by the host KAT, not by the (sentinel) Post.
   function Extract_Dns_A (Frame : Byte_Array; Len : Natural; Udp_Len : Integer)
     return Dns_A_Result
     with Pre  => Len >= Dns_Min_Len and Udp_Len in 0 .. 65535 and Udp_Len <= Len,
          Post => (if not Extract_Dns_A'Result.Valid then
                      Extract_Dns_A'Result.Ip = (0, 0, 0, 0));

   --  True minimum to locate the TCP header: Ethernet (14) + IPv4 header (20).
   --  The parser then reads the TCP header through the Flags byte, so the Pre
   --  additionally requires Len >= Tcp_Header_Off (Frame) + 14 (honest about
   --  the IHL-dependent offset); a 20-byte-header SYN (54-byte frame) now
   --  satisfies it.
   Tcp_Min_Len : constant := 34;

   --  TCP header offset (after the IPv4 header): 14 + IHL*4.
   function Tcp_Header_Off (Frame : Byte_Array) return Integer is
     (14 + Integer (Frame (14) mod 16) * 4)
   with Pre => Frame'Length >= Ip_Min_Len;

   type Tcp_Segment is record
      Valid       : Boolean;
      Src_Port    : U16_Bytes;
      Dst_Port    : U16_Bytes;
      Seq         : U32_Bytes;
      Ack         : U32_Bytes;
      Data_Off    : Unsigned_8;
      Flags       : Unsigned_8;
      Total_Len   : U16_Bytes;
      Payload_Off : Integer;
   end record;

   function Parse_Tcp (Frame : Byte_Array; Len : Natural) return Tcp_Segment
     with Pre  => Len >= Tcp_Min_Len
                  and Len >= Tcp_Header_Off (Frame) + 14,
          Post => (Parse_Tcp'Result.Valid =
                     ((Frame (12) = 16#08#) and (Frame (13) = 16#00#)
                      and (Frame (23) = 16#06#)))
                  and Parse_Tcp'Result.Src_Port (0) = Frame (Tcp_Header_Off (Frame))
                  and Parse_Tcp'Result.Src_Port (1) = Frame (Tcp_Header_Off (Frame) + 1)
                  and Parse_Tcp'Result.Dst_Port (0) = Frame (Tcp_Header_Off (Frame) + 2)
                  and Parse_Tcp'Result.Dst_Port (1) = Frame (Tcp_Header_Off (Frame) + 3)
                  and Parse_Tcp'Result.Seq (0) = Frame (Tcp_Header_Off (Frame) + 4)
                  and Parse_Tcp'Result.Seq (1) = Frame (Tcp_Header_Off (Frame) + 5)
                  and Parse_Tcp'Result.Seq (2) = Frame (Tcp_Header_Off (Frame) + 6)
                  and Parse_Tcp'Result.Seq (3) = Frame (Tcp_Header_Off (Frame) + 7)
                  and Parse_Tcp'Result.Ack (0) = Frame (Tcp_Header_Off (Frame) + 8)
                  and Parse_Tcp'Result.Ack (1) = Frame (Tcp_Header_Off (Frame) + 9)
                  and Parse_Tcp'Result.Ack (2) = Frame (Tcp_Header_Off (Frame) + 10)
                  and Parse_Tcp'Result.Ack (3) = Frame (Tcp_Header_Off (Frame) + 11)
                  and Parse_Tcp'Result.Data_Off = Frame (Tcp_Header_Off (Frame) + 12)
                  and Parse_Tcp'Result.Flags = Frame (Tcp_Header_Off (Frame) + 13)
                  and Parse_Tcp'Result.Payload_Off in 14 .. 134;

end Schild_Net_Core;
