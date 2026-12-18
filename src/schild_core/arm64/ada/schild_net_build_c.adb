-- Copyright (C) 2026 Aleksandr Irganov
-- SPDX-License-Identifier: GPL-2.0-only

with Schild_Net_Build;   use Schild_Net_Build;
with Schild_Net_Checksum; use Schild_Net_Checksum;
with System.Address_To_Access_Conversions;

package body Schild_Net_Build_C with SPARK_Mode => Off is

   package Cvt    is new System.Address_To_Access_Conversions (Byte_Array);
   package Mac_Cvt is new System.Address_To_Access_Conversions (Mac_Address);
   package Ip_Cvt  is new System.Address_To_Access_Conversions (IPv4_Address);

   procedure Schild_Build_Arp
     (Frame : System.Address; Mac, Src_Ip, Dst_Ip : System.Address) is
   begin
      Schild_Net_Build.Build_Arp (Cvt.To_Pointer (Frame).all,
        Mac_Cvt.To_Pointer (Mac).all, Ip_Cvt.To_Pointer (Src_Ip).all,
        Ip_Cvt.To_Pointer (Dst_Ip).all);
   end Schild_Build_Arp;

   procedure Schild_Build_Arp_Reply
     (Frame : System.Address; Mac, Our_Ip : System.Address) is
   begin
      Schild_Net_Build.Build_Arp_Reply (Cvt.To_Pointer (Frame).all,
        Mac_Cvt.To_Pointer (Mac).all, Ip_Cvt.To_Pointer (Our_Ip).all);
   end Schild_Build_Arp_Reply;

   procedure Schild_Build_Ipv4
     (Frame : System.Address; Total_Len, Proto : Integer;
      Src_Ip, Dst_Ip : System.Address) is
   begin
      Schild_Net_Build.Build_Ipv4 (Cvt.To_Pointer (Frame).all,
        Unsigned_16 (Total_Len), Unsigned_8 (Proto),
        Ip_Cvt.To_Pointer (Src_Ip).all, Ip_Cvt.To_Pointer (Dst_Ip).all);
   end Schild_Build_Ipv4;

   procedure Schild_Build_Udp
     (Frame : System.Address; Sport, Dport, Len : Integer) is
   begin
      Schild_Net_Build.Build_Udp (Cvt.To_Pointer (Frame).all,
        Unsigned_16 (Sport), Unsigned_16 (Dport), Unsigned_16 (Len));
   end Schild_Build_Udp;

   procedure Schild_Build_Dhcp_Discover
     (Frame : System.Address; Mac : System.Address) is
   begin
      Schild_Net_Build.Build_Dhcp_Discover
        (Cvt.To_Pointer (Frame).all, Mac_Cvt.To_Pointer (Mac).all);
   end Schild_Build_Dhcp_Discover;

   procedure Schild_Build_Dns_Query (Frame : System.Address) is
   begin
      Schild_Net_Build.Build_Dns_Query (Cvt.To_Pointer (Frame).all);
   end Schild_Build_Dns_Query;

   procedure Schild_Build_Tcp_Frame
     (Frame : System.Address;
      Dst_Mac, Src_Mac, Src_Ip, Dst_Ip : System.Address;
      Sport, Dport : Integer; Seq, Ack : Unsigned_32; Flags : Unsigned_8) is
   begin
      Schild_Net_Build.Build_Tcp_Frame (Cvt.To_Pointer (Frame).all,
        Mac_Cvt.To_Pointer (Dst_Mac).all, Mac_Cvt.To_Pointer (Src_Mac).all,
        Ip_Cvt.To_Pointer (Src_Ip).all, Ip_Cvt.To_Pointer (Dst_Ip).all,
        Unsigned_16 (Sport), Unsigned_16 (Dport), Seq, Ack, Flags);
   end Schild_Build_Tcp_Frame;

   function Schild_Checksum_Inet (Buf : System.Address; Len : Integer)
     return Unsigned_16 is
   begin
      return Schild_Net_Checksum.Checksum_Inet
               (Cvt.To_Pointer (Buf).all, 0, Len - 1);
   end Schild_Checksum_Inet;

   function Schild_Checksum_Pseudo
     (Src_Ip, Dst_Ip : System.Address; Proto : Integer;
      Payload : System.Address; Len : Integer) return Unsigned_16 is
   begin
      return Schild_Net_Checksum.Checksum_Pseudo
               (Ip_Cvt.To_Pointer (Src_Ip).all, Ip_Cvt.To_Pointer (Dst_Ip).all,
                Unsigned_8 (Proto), Cvt.To_Pointer (Payload).all, 0, Len - 1);
   end Schild_Checksum_Pseudo;

end Schild_Net_Build_C;
