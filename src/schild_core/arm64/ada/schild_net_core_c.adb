-- Copyright (C) 2026 Aleksandr Irganov
-- SPDX-License-Identifier: GPL-2.0-only

with System.Address_To_Access_Conversions;

package body Schild_Net_Core_C with SPARK_Mode => Off is

   subtype Frame_Buffer is Byte_Array (0 .. 2047);
   package Cvt is new System.Address_To_Access_Conversions (Frame_Buffer);

   function Schild_Parse_Dhcp_Offer
     (Frame : System.Address; Yiaddr : out IPv4_Address) return Integer
   is
      R : Dhcp_Offer := Parse_Dhcp_Offer (Cvt.To_Pointer (Frame).all);
   begin
      Yiaddr := R.Yiaddr;
      return (if R.Valid then 1 else 0);
   end Schild_Parse_Dhcp_Offer;

   function Schild_Parse_Dns_Reply
     (Frame : System.Address; Ip : out IPv4_Address) return Integer
   is
      R : Dns_Reply := Parse_Dns_Reply (Cvt.To_Pointer (Frame).all);
   begin
      Ip := R.Ip;
      return (if R.Valid then 1 else 0);
   end Schild_Parse_Dns_Reply;

   function Schild_Parse_Tcp
     (Frame : System.Address;
      Seq, Ack : out Unsigned_32;
      Flags    : out Unsigned_8;
      Dlen     : out Integer;
      Payload_Off : out Integer) return Integer
   is
      R : Tcp_Segment := Parse_Tcp (Cvt.To_Pointer (Frame).all);
   begin
      Seq         := R.Seq;
      Ack         := R.Ack;
      Flags       := R.Flags;
      Dlen        := R.Dlen;
      Payload_Off := R.Payload_Off;
      return (if R.Valid then 1 else 0);
   end Schild_Parse_Tcp;

end Schild_Net_Core_C;
