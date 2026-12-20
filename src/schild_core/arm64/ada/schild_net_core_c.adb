-- Copyright (C) 2026 Aleksandr Irganov
-- SPDX-License-Identifier: GPL-2.0-only

with System.Address_To_Access_Conversions;
with Schild_Net_Frame; use Schild_Net_Frame;

package body Schild_Net_Core_C with SPARK_Mode => Off is

   package Cvt is new System.Address_To_Access_Conversions (Byte_Array);

   function U16_Of (B : U16_Bytes) return Unsigned_16 is
   begin
      return Shift_Left (Unsigned_16 (B (0)), 8) or Unsigned_16 (B (1));
   end U16_Of;

   function U32_Of (B : U32_Bytes) return Unsigned_32 is
   begin
      return Shift_Left (Unsigned_32 (B (0)), 24)
             or Shift_Left (Unsigned_32 (B (1)), 16)
             or Shift_Left (Unsigned_32 (B (2)), 8)
             or Unsigned_32 (B (3));
   end U32_Of;

   function Schild_Parse_Dhcp_Offer
     (Frame : System.Address; Len : Integer; Yiaddr : out IPv4_Address)
     return Integer
   is
      R : Dhcp_Offer := Parse_Dhcp_Offer (Cvt.To_Pointer (Frame).all, Len);
   begin
      Yiaddr := R.Yiaddr;
      return (if R.Valid then 1 else 0);
   end Schild_Parse_Dhcp_Offer;

   function Schild_Parse_Dns_Reply
     (Frame : System.Address; Len : Integer; Ip : out IPv4_Address)
     return Integer
   is
      F      : Byte_Array := Cvt.To_Pointer (Frame).all;
      H      : Dns_Header := Parse_Dns_Header (F, Len);
      Udp_Len : Unsigned_16 := U16_Of (H.Udp_Len);
      A      : Dns_A_Result := Extract_Dns_A (F, Len, Integer (Udp_Len));
   begin
      Ip := A.Ip;
      return (if H.Valid and A.Valid then 1 else 0);
   end Schild_Parse_Dns_Reply;

   function Schild_Parse_Tcp
     (Frame : System.Address; Len : Integer;
      Seq, Ack : out Unsigned_32;
      Flags    : out Unsigned_8;
      Dlen     : out Integer;
      Payload_Off : out Integer) return Integer
   is
      R     : Tcp_Segment := Parse_Tcp (Cvt.To_Pointer (Frame).all, Len);
      Total : Unsigned_16 := U16_Of (R.Total_Len);
   begin
      Seq         := U32_Of (R.Seq);
      Ack         := U32_Of (R.Ack);
      Flags       := R.Flags;
      Dlen        := Integer (Total) - (R.Payload_Off - 14);
      if Dlen < 0 then
         Dlen := 0;
      end if;
      Payload_Off := R.Payload_Off;
      return (if R.Valid then 1 else 0);
   end Schild_Parse_Tcp;

   function Schild_Find_Http_Body_End
     (Frame : System.Address; Len : Integer) return Integer
   is
      F : Byte_Array := Cvt.To_Pointer (Frame).all;
   begin
      return Find_Http_Body_End (F, 0, Len - 1);
   end Schild_Find_Http_Body_End;

end Schild_Net_Core_C;
