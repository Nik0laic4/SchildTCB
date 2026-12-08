-- Copyright (C) 2026 Aleksandr Irganov
-- SPDX-License-Identifier: GPL-2.0-only

package body Schild_Net_Core with SPARK_Mode => On is

   function U16_At (Frame : Byte_Array; I : Byte_Index) return Unsigned_16 is
   begin
      return Shift_Left (Unsigned_16 (Frame (I)), 8)
             or Unsigned_16 (Frame (I + 1));
   end U16_At;

   function U32_At (Frame : Byte_Array; I : Byte_Index) return Unsigned_32 is
   begin
      return Shift_Left (Unsigned_32 (Frame (I)), 24)
             or Shift_Left (Unsigned_32 (Frame (I + 1)), 16)
             or Shift_Left (Unsigned_32 (Frame (I + 2)), 8)
             or Unsigned_32 (Frame (I + 3));
   end U32_At;

   function Parse_Ipv4 (Frame : Byte_Array) return IPv4_Header is
   begin
      return (Proto     => Frame (23),
              Total_Len => U16_At (Frame, 16),
              Src       => (Frame (26), Frame (27), Frame (28), Frame (29)),
              Dst       => (Frame (30), Frame (31), Frame (32), Frame (33)));
   end Parse_Ipv4;

   function Parse_Arp (Frame : Byte_Array) return Arp_Frame is
   begin
      return (Opcode     => U16_At (Frame, 20),
              Sender_Mac => (Frame (22), Frame (23), Frame (24),
                             Frame (25), Frame (26), Frame (27)),
              Sender_Ip  => (Frame (28), Frame (29), Frame (30), Frame (31)),
              Target_Ip  => (Frame (38), Frame (39), Frame (40), Frame (41)));
   end Parse_Arp;

   function Parse_Udp (Frame : Byte_Array) return Udp_Header is
   begin
      return (Sport => U16_At (Frame, 34),
              Dport => U16_At (Frame, 36),
              Len   => U16_At (Frame, 38));
   end Parse_Udp;

   function Parse_Dhcp_Offer (Frame : Byte_Array) return Dhcp_Offer is
      Valid : constant Boolean :=
        U16_At (Frame, 12) = Ether_Type_IPv4
        and Frame (23) = 16#11#
        and U16_At (Frame, 36) = 16#0044#
        and Frame (42) = 16#02#;
   begin
      return (Valid  => Valid,
              Yiaddr => (Frame (58), Frame (59), Frame (60), Frame (61)));
   end Parse_Dhcp_Offer;

   function Parse_Dns_Reply (Frame : Byte_Array) return Dns_Reply is
      Udp_Len : Unsigned_16 := U16_At (Frame, 38);
      Plen    : Integer := Integer (Udp_Len) - 8;
      Header_Ok : constant Boolean :=
        U16_At (Frame, 12) = Ether_Type_IPv4
        and Frame (23) = 16#11#
        and U16_At (Frame, 34) = 16#0035#
        and Frame (42) = 16#12# and Frame (43) = 16#34#
        and (Frame (44) and 16#80#) /= 0
        and U16_At (Frame, 48) /= 0;
      Plen_Ok : constant Boolean := Plen >= 4 and Plen <= Frame'Length - 42;
      Valid : constant Boolean := Header_Ok and Plen_Ok;
   begin
      if Plen_Ok then
         return (Valid => Valid,
                 Ip => (Frame (42 + Plen - 4), Frame (42 + Plen - 3),
                        Frame (42 + Plen - 2), Frame (42 + Plen - 1)));
      else
         return (Valid => Valid, Ip => (0, 0, 0, 0));
      end if;
   end Parse_Dns_Reply;

   function Parse_Tcp (Frame : Byte_Array) return Tcp_Segment is
      Ihl    : Integer := Integer (Frame (14) and 16#0f#) * 4;
      Tcp_Off : Integer := 14 + Ihl;
      Doff   : Integer := Integer (Frame (Tcp_Off + 12)) / 16 * 4;
      Total  : Unsigned_16 := U16_At (Frame, 16);
      Dlen   : Integer := Integer'Max (0, Integer (Total) - Ihl - Doff);
      Valid  : constant Boolean :=
        U16_At (Frame, 12) = Ether_Type_IPv4
        and Frame (23) = 16#06#;
   begin
      return (Valid       => Valid,
              Seq         => U32_At (Frame, Tcp_Off + 4),
              Ack         => U32_At (Frame, Tcp_Off + 8),
              Flags       => Frame (Tcp_Off + 13),
              Dlen        => Dlen,
              Payload_Off => Tcp_Off + Doff);
   end Parse_Tcp;

end Schild_Net_Core;
