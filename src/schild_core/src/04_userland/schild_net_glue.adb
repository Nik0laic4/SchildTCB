-- Copyright (C) 2026 Aleksandr Irganov
-- SPDX-License-Identifier: GPL-2.0-only

package body Schild_Net_Glue with SPARK_Mode => On is

   function To_U16 (B : U16_Bytes) return Unsigned_16 is
   begin
      return Shift_Left (Unsigned_16 (B (0)), 8) or Unsigned_16 (B (1));
   end To_U16;

   function To_U32 (B : IPv4_Address) return Unsigned_32 is
   begin
      return Shift_Left (Unsigned_32 (B (0)), 24)
        or Shift_Left (Unsigned_32 (B (1)), 16)
        or Shift_Left (Unsigned_32 (B (2)), 8)
        or Unsigned_32 (B (3));
   end To_U32;

   function To_U32 (B : U32_Bytes) return Unsigned_32 is
   begin
      return Shift_Left (Unsigned_32 (B (0)), 24)
        or Shift_Left (Unsigned_32 (B (1)), 16)
        or Shift_Left (Unsigned_32 (B (2)), 8)
        or Unsigned_32 (B (3));
   end To_U32;

   function Ipv4_Checksum (Frame : Byte_Array) return Unsigned_16 is
      Sum : Unsigned_32 := 0;
   begin
      for I in 0 .. 9 loop
         Sum := Sum + Unsigned_32 (
           Shift_Left (Unsigned_16 (Frame (14 + 2 * I)), 8)
           or Unsigned_16 (Frame (14 + 2 * I + 1)));
         pragma Loop_Invariant (Sum <= Unsigned_32 (I + 1) * 65535);
      end loop;
      while Sum > 65535 loop
         pragma Loop_Variant (Decreases => Sum);
         Sum := (Sum mod 65536) + (Sum / 65536);
      end loop;
      return Unsigned_16 (65535 - (Sum mod 65536));
   end Ipv4_Checksum;

   function Ipv4_Is_For_Us (Dst : IPv4_Address; Our_IP : Unsigned_32) return Boolean is
   begin
      return To_U32 (Dst) = Our_IP;
   end Ipv4_Is_For_Us;

   function Ipv4_Header_Valid (Frame : Byte_Array) return Boolean is
   begin
      return Ipv4_Checksum (Frame) = 0;
   end Ipv4_Header_Valid;

   function Tcp_Checksum (Frame : Byte_Array; Len : Natural) return Unsigned_16 is
      Tcp_Off : constant Integer := Tcp_Header_Off (Frame);
      Seg_Len : constant Integer := Tcp_Seg_Len (Frame);
      Words   : constant Integer := Seg_Len / 2;
      Sum     : Unsigned_32 := 0;
   begin
      pragma Unreferenced (Len);

      --  Pseudo-header (RFC 793): src IP (two 16-bit words), dst IP (two
      --  words), zero + proto 6 (one word), TCP length (one word).
      Sum := Sum + Unsigned_32 (To_U16 ((Frame (26), Frame (27))));
      Sum := Sum + Unsigned_32 (To_U16 ((Frame (28), Frame (29))));
      Sum := Sum + Unsigned_32 (To_U16 ((Frame (30), Frame (31))));
      Sum := Sum + Unsigned_32 (To_U16 ((Frame (32), Frame (33))));
      Sum := Sum + 6;                              -- 0x0006 = zero + proto TCP
      Sum := Sum + Unsigned_32 (Seg_Len);          -- TCP length

      --  Segment words (the stored checksum field is included, so a valid
      --  segment folds to 0xFFFF and its complement is 0).
      for I in 0 .. Words - 1 loop
         Sum := Sum + Unsigned_32 (To_U16 ((Frame (Tcp_Off + 2 * I),
                                             Frame (Tcp_Off + 2 * I + 1))));
         pragma Loop_Invariant (Sum <= Unsigned_32 (6 + I + 1) * 65535);
      end loop;

      if Seg_Len mod 2 = 1 then
         Sum := Sum + Shift_Left (Unsigned_32 (Frame (Tcp_Off + Seg_Len - 1)), 8);
      end if;

      while Sum > 65535 loop
         pragma Loop_Variant (Decreases => Sum);
         Sum := (Sum mod 65536) + (Sum / 65536);
      end loop;
      return Unsigned_16 (65535 - (Sum mod 65536));
   end Tcp_Checksum;

   function Tcp_Header_Valid (Frame : Byte_Array; Len : Natural) return Boolean is
   begin
      return Tcp_Checksum (Frame, Len) = 0;
   end Tcp_Header_Valid;

end Schild_Net_Glue;
