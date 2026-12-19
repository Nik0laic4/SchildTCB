-- Copyright (C) 2026 Aleksandr Irganov
-- SPDX-License-Identifier: GPL-2.0-only

-- C-visible wrapper around the proved packet builders (Schild_Net_Build) and
-- checksums (Schild_Net_Checksum).  Off because the System.Address ->
-- Byte_Array/Mac_Address/IPv4_Address conversions and the C export are the
-- trusted seam (same boundary as schild_net_core_c).
-- Requirement: GENET-HLR-10 (SPARK builders/checksums wired into the driver).
--
-- Buffer contract: every `Frame`/`Buf`/`Payload` pointer targets a fixed
-- 2048-byte buffer.  Each builder writes only the bytes at its fixed protocol
-- offsets (documented below); it never writes past offset 285 (the DHCP
-- DISCOVER template).  The checksum functions read only `Len` bytes.

with Schild_Net_Core; use Schild_Net_Core;
with Interfaces;      use Interfaces;
with System;

package Schild_Net_Build_C with SPARK_Mode => Off is

   procedure Schild_Build_Arp
     (Frame : System.Address; Mac, Src_Ip, Dst_Ip : System.Address)
     with Export, Convention => C, External_Name => "schild_build_arp";

   procedure Schild_Build_Arp_Reply
     (Frame : System.Address; Mac, Our_Ip : System.Address)
     with Export, Convention => C, External_Name => "schild_build_arp_reply";

   procedure Schild_Build_Ipv4
     (Frame : System.Address; Total_Len, Proto : Integer;
      Src_Ip, Dst_Ip : System.Address)
     with Export, Convention => C, External_Name => "schild_build_ipv4";

   procedure Schild_Build_Udp
     (Frame : System.Address; Sport, Dport, Len : Integer)
     with Export, Convention => C, External_Name => "schild_build_udp";

   procedure Schild_Build_Dhcp_Discover
     (Frame : System.Address; Mac : System.Address)
     with Export, Convention => C, External_Name => "schild_build_dhcp_discover";

   procedure Schild_Build_Dns_Query
     (Frame : System.Address)
     with Export, Convention => C, External_Name => "schild_build_dns_query";

   procedure Schild_Build_Tcp_Frame
     (Frame : System.Address;
      Dst_Mac, Src_Mac, Src_Ip, Dst_Ip : System.Address;
      Sport, Dport : Integer; Seq, Ack : Unsigned_32; Flags : Unsigned_8)
     with Export, Convention => C, External_Name => "schild_build_tcp_frame";

   --  RFC 1071 over Buf[0 .. Len-1] (the C internet_checksum).
   function Schild_Checksum_Inet (Buf : System.Address; Len : Integer)
     return Unsigned_16
     with Export, Convention => C, External_Name => "schild_checksum_inet";

   --  RFC 768/1071 pseudo-header + transport segment over Payload[0 .. Len-1].
   function Schild_Checksum_Pseudo
     (Src_Ip, Dst_Ip : System.Address; Proto : Integer;
      Payload : System.Address; Len : Integer) return Unsigned_16
     with Export, Convention => C, External_Name => "schild_checksum_pseudo";

end Schild_Net_Build_C;
