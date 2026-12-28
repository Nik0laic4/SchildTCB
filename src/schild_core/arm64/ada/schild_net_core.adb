-- Copyright (C) 2026 Aleksandr Irganov
-- SPDX-License-Identifier: GPL-2.0-only

package body Schild_Net_Core with SPARK_Mode => On is

   function Parse_Ipv4 (Frame : Byte_Array; Len : Natural) return IPv4_Header is
      pragma Unreferenced (Len);
   begin
      return (Proto     => Frame (23),
              Total_Len => (Frame (16), Frame (17)),
              Src       => (Frame (26), Frame (27), Frame (28), Frame (29)),
              Dst       => (Frame (30), Frame (31), Frame (32), Frame (33)));
   end Parse_Ipv4;

   function Parse_Arp (Frame : Byte_Array; Len : Natural) return Arp_Frame is
      pragma Unreferenced (Len);
   begin
      return (Opcode     => (Frame (20), Frame (21)),
              Sender_Mac => (Frame (22), Frame (23), Frame (24),
                             Frame (25), Frame (26), Frame (27)),
              Sender_Ip  => (Frame (28), Frame (29), Frame (30), Frame (31)),
              Target_Ip  => (Frame (38), Frame (39), Frame (40), Frame (41)));
   end Parse_Arp;

   function Parse_Udp (Frame : Byte_Array; Len : Natural) return Udp_Header is
      pragma Unreferenced (Len);
   begin
      return (Sport => (Frame (34), Frame (35)),
              Dport => (Frame (36), Frame (37)),
              Len   => (Frame (38), Frame (39)));
   end Parse_Udp;

   function Parse_Dhcp_Offer (Frame : Byte_Array; Len : Natural) return Dhcp_Offer is
      pragma Unreferenced (Len);
      Valid : constant Boolean :=
        Frame (12) = 16#08# and Frame (13) = 16#00#
        and Frame (23) = 16#11#
        and Frame (36) = 16#00# and Frame (37) = 16#44#
        and Frame (42) = 16#02#;
   begin
      return (Valid  => Valid,
              Yiaddr => (Frame (58), Frame (59), Frame (60), Frame (61)));
   end Parse_Dhcp_Offer;

   function Parse_Dns_Header (Frame : Byte_Array; Len : Natural) return Dns_Header is
      pragma Unreferenced (Len);
      Valid : constant Boolean :=
        Frame (12) = 16#08# and Frame (13) = 16#00#
        and Frame (23) = 16#11#
        and Frame (34) = 16#00# and Frame (35) = 16#35#
        and Frame (42) = 16#12# and Frame (43) = 16#34#
        and (Frame (44) and 16#80#) /= 0
        and (Frame (48) /= 16#00# or Frame (49) /= 16#00#)
        and (Frame (38) /= 16#00# or Frame (39) >= 12);
   begin
      return (Valid   => Valid,
              Udp_Len => (Frame (38), Frame (39)));
   end Parse_Dns_Header;

   function Extract_Dns_A (Frame : Byte_Array; Len : Natural; Udp_Len : Integer)
     return Dns_A_Result is
      pragma Unreferenced (Len);
      Plen : constant Integer := Udp_Len - 8;
      Off  : Integer;
   begin
      if Plen >= 45 and Plen <= Frame'Length - 42 then
         Off := 42 + 12;
         --  Skip the question QNAME (length-prefixed labels, 0-terminated).
         while Off < 42 + Plen and then Frame (Off) /= 0 loop
            pragma Loop_Invariant (Off in 54 .. 42 + Plen);
            pragma Loop_Variant (Increases => Off);
            Off := Off + Integer (Frame (Off)) + 1;
         end loop;
         if Off < 42 + Plen then
            Off := Off + 1 + 4;
            --  Skip the answer NAME (compression pointer 0xC0 or full labels).
            if Off < 42 + Plen then
               if Frame (Off) = 16#C0# then
                  Off := Off + 2;
               else
                  while Off < 42 + Plen and then Frame (Off) /= 0 loop
                     pragma Loop_Invariant (Off in 54 .. 42 + Plen);
                     pragma Loop_Variant (Increases => Off);
                     Off := Off + Integer (Frame (Off)) + 1;
                  end loop;
                  Off := Off + 1;
               end if;
               --  TYPE=A (2) + CLASS (2) + TTL (4) + RDLENGTH=4 (2) + RDATA (4).
               if Off + 14 <= 42 + Plen
                 and then Frame (Off) = 16#00# and then Frame (Off + 1) = 16#01#
                 and then Frame (Off + 8) = 16#00# and then Frame (Off + 9) = 16#04# then
                  return (Valid => True,
                          Ip    => (Frame (Off + 10), Frame (Off + 11),
                                    Frame (Off + 12), Frame (Off + 13)));
               end if;
            end if;
         end if;
      end if;
      return (Valid => False, Ip => (0, 0, 0, 0));
   end Extract_Dns_A;

   function Parse_Tcp (Frame : Byte_Array; Len : Natural) return Tcp_Segment is
      pragma Unreferenced (Len);
      Ihl     : constant Integer := Integer (Frame (14) mod 16) * 4;
      Tcp_Off : constant Integer := 14 + Ihl;
      Doff    : constant Integer := Integer (Frame (Tcp_Off + 12)) / 16 * 4;
      Valid   : constant Boolean :=
        Frame (12) = 16#08# and Frame (13) = 16#00#
        and Frame (23) = 16#06#;
   begin
      pragma Assert (Ihl in 0 .. 60);
      pragma Assert (Doff in 0 .. 60);
      return (Valid       => Valid,
              Src_Port    => (Frame (Tcp_Off), Frame (Tcp_Off + 1)),
              Dst_Port    => (Frame (Tcp_Off + 2), Frame (Tcp_Off + 3)),
              Seq         => (Frame (Tcp_Off + 4), Frame (Tcp_Off + 5),
                              Frame (Tcp_Off + 6), Frame (Tcp_Off + 7)),
              Ack         => (Frame (Tcp_Off + 8), Frame (Tcp_Off + 9),
                              Frame (Tcp_Off + 10), Frame (Tcp_Off + 11)),
              Data_Off    => Frame (Tcp_Off + 12),
              Flags       => Frame (Tcp_Off + 13),
              Total_Len   => (Frame (16), Frame (17)),
              Payload_Off => Tcp_Off + Doff);
   end Parse_Tcp;

end Schild_Net_Core;
