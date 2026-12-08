-- Copyright (C) 2026 Aleksandr Irganov
-- SPDX-License-Identifier: GPL-2.0-only

-- =============================================================================
-- Schild TCB — provable ARM64 protocol parsing core (P1 untrusted-input path).
--
-- Port of the C parsers (net_test.c / genet.c) to SPARK Level 4, so the
-- network input path is memory-safe (no out-of-bounds) and can be lifted to
-- Tier A.  Reference: x86_64 Schild_Http_Core (THREAT_MODEL T1 analogue).
-- Requirement: GENET-HLR-10 (SPARK verification of the protocol parsers).
-- =============================================================================

with Interfaces; use Interfaces;

package Schild_Net_Core with SPARK_Mode => On is

   --  RX frame buffer is 2048 bytes (RX_BUF_LENGTH in genet.h); the index
   --  subtype bounds every fixed-offset access the parsers make.
   subtype Byte_Index is Integer range 0 .. 2047;
   type Byte_Array is array (Byte_Index range <>) of Unsigned_8;

   type IPv4_Address is array (0 .. 3) of Unsigned_8;
   type Mac_Address  is array (0 .. 5) of Unsigned_8;

   Ether_Type_ARP  : constant Unsigned_16 := 16#0806#;
   Ether_Type_IPv4 : constant Unsigned_16 := 16#0800#;

   Ip_Min_Len  : constant := 34;   --  14 (Ethernet) + 20 (IPv4)
   Arp_Min_Len : constant := 42;   --  14 (Ethernet) + 28 (ARP)
   Udp_Min_Len : constant := 42;   --  14 + 20 (IPv4) + 8 (UDP)

   --  Big-endian 16-bit extraction.  Shift_Left keeps the VC linear (the
   --  inline * 256 equivalent is non-linear and slow for the prover).
   function U16_At (Frame : Byte_Array; I : Byte_Index) return Unsigned_16
     with Pre  => I + 1 in Frame'Range,
          Post => U16_At'Result =
                    (Shift_Left (Unsigned_16 (Frame (I)), 8)
                     or Unsigned_16 (Frame (I + 1)));

   --  Big-endian 32-bit extraction (seq/ack).
   function U32_At (Frame : Byte_Array; I : Byte_Index) return Unsigned_32
     with Pre  => I + 3 in Frame'Range,
          Post => U32_At'Result =
                    (Shift_Left (Unsigned_32 (Frame (I)), 24)
                     or Shift_Left (Unsigned_32 (Frame (I + 1)), 16)
                     or Shift_Left (Unsigned_32 (Frame (I + 2)), 8)
                     or Unsigned_32 (Frame (I + 3)));

   --  IPv4 header fields (no options).  Frame offsets: EtherType 12..13,
   --  version/IHL 14, total length 16..17, protocol 23, src 26..29, dst 30..33.
   type IPv4_Header is record
      Proto     : Unsigned_8;
      Total_Len : Unsigned_16;
      Src       : IPv4_Address;
      Dst       : IPv4_Address;
   end record;

   --  ARP-over-Ethernet fields (offset 14..41).  Opcode: 1=who-has, 2=is-at.
   type Arp_Frame is record
      Opcode     : Unsigned_16;
      Sender_Mac : Mac_Address;
      Sender_Ip  : IPv4_Address;
      Target_Ip  : IPv4_Address;
   end record;

   --  UDP header fields (offset 34..41; IPv4 header at 14..33).
   type Udp_Header is record
      Sport : Unsigned_16;
      Dport : Unsigned_16;
      Len   : Unsigned_16;
   end record;

   function Parse_Ipv4 (Frame : Byte_Array) return IPv4_Header
     with Pre  => Frame'Length >= Ip_Min_Len,
          Post => Parse_Ipv4'Result.Proto     = Frame (23)
                  and Parse_Ipv4'Result.Total_Len = U16_At (Frame, 16)
                  and Parse_Ipv4'Result.Src (0) = Frame (26)
                  and Parse_Ipv4'Result.Src (1) = Frame (27)
                  and Parse_Ipv4'Result.Src (2) = Frame (28)
                  and Parse_Ipv4'Result.Src (3) = Frame (29)
                  and Parse_Ipv4'Result.Dst (0) = Frame (30)
                  and Parse_Ipv4'Result.Dst (1) = Frame (31)
                  and Parse_Ipv4'Result.Dst (2) = Frame (32)
                  and Parse_Ipv4'Result.Dst (3) = Frame (33);

   function Parse_Arp (Frame : Byte_Array) return Arp_Frame
     with Pre  => Frame'Length >= Arp_Min_Len,
          Post => Parse_Arp'Result.Opcode = U16_At (Frame, 20)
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

   function Parse_Udp (Frame : Byte_Array) return Udp_Header
     with Pre  => Frame'Length >= Udp_Min_Len,
          Post => Parse_Udp'Result.Sport = U16_At (Frame, 34)
                  and Parse_Udp'Result.Dport = U16_At (Frame, 36)
                  and Parse_Udp'Result.Len   = U16_At (Frame, 38);

   --  DHCP BOOTREPLY: the yiaddr (offered IP) is the BOOTP yiaddr field, 16
   --  bytes into the BOOTP header (frame offset 42 + 16 = 58..61).
   Dhcp_Min_Len : constant := 62;   --  14 + 20 + 8 (UDP) + 20 (BOOTP min)

   type Dhcp_Offer is record
      Valid  : Boolean;
      Yiaddr : IPv4_Address;
   end record;

   function Parse_Dhcp_Offer (Frame : Byte_Array) return Dhcp_Offer
     with Pre  => Frame'Length >= Dhcp_Min_Len,
          Post => Parse_Dhcp_Offer'Result.Valid =
                    (U16_At (Frame, 12) = Ether_Type_IPv4
                     and Frame (23) = 16#11#          --  proto UDP
                     and U16_At (Frame, 36) = 16#0044# --  UDP dport 68
                     and Frame (42) = 16#02#)          --  BOOTREPLY
                  and Parse_Dhcp_Offer'Result.Yiaddr (0) = Frame (58)
                  and Parse_Dhcp_Offer'Result.Yiaddr (1) = Frame (59)
                  and Parse_Dhcp_Offer'Result.Yiaddr (2) = Frame (60)
                  and Parse_Dhcp_Offer'Result.Yiaddr (3) = Frame (61);

   --  DNS A-reply: the IPv4 answer is the last 4 bytes of the DNS payload
   --  (frame offset 42 + Plen - 4 .. 42 + Plen - 1, Plen = UDP length - 8).
   Dns_Min_Len : constant := 42;   --  14 + 20 + 8 (UDP header)

   type Dns_Reply is record
      Valid : Boolean;
      Ip    : IPv4_Address;
   end record;

   function Parse_Dns_Reply (Frame : Byte_Array) return Dns_Reply
     with Pre  => Frame'Length >= Dns_Min_Len,
          Post => Parse_Dns_Reply'Result.Valid =
                    (U16_At (Frame, 12) = Ether_Type_IPv4
                     and Frame (23) = 16#11#            --  proto UDP
                     and U16_At (Frame, 34) = 16#0035#  --  UDP sport 53
                     and Frame (42) = 16#12# and Frame (43) = 16#34#  --  ID
                     and (Frame (44) and 16#80#) /= 0    --  QR = response
                     and U16_At (Frame, 48) /= 0         --  ANCOUNT > 0
                     and Integer (U16_At (Frame, 38)) - 8 >= 4
                     and Integer (U16_At (Frame, 38)) - 8 <= Frame'Length - 42);

   --  TCP segment: IHL (IPv4 header, 0..60) + DOFF (TCP data offset, 0..60).
   --  The header fields (seq/ack/flags) live at frame offset 14+IHL+4..+13;
   --  the max header access is 14+60+13 = 87.
   Tcp_Min_Len : constant := 88;   --  14 + 60 (max IHL) + 14 (TCP min)

   type Tcp_Segment is record
      Valid      : Boolean;
      Seq        : Unsigned_32;
      Ack        : Unsigned_32;
      Flags      : Unsigned_8;
      Dlen       : Integer;   --  payload length (total - IHL - DOFF, clamped >= 0)
      Payload_Off : Integer;  --  frame offset of the payload (14 + IHL + DOFF)
   end record;

   function Parse_Tcp (Frame : Byte_Array) return Tcp_Segment
     with Pre  => Frame'Length >= Tcp_Min_Len,
          Post => Parse_Tcp'Result.Valid =
                    (U16_At (Frame, 12) = Ether_Type_IPv4
                     and Frame (23) = 16#06#)
                  and Parse_Tcp'Result.Payload_Off in 14 .. 134;

end Schild_Net_Core;
