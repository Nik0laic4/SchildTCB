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

end Schild_Net_Glue;
