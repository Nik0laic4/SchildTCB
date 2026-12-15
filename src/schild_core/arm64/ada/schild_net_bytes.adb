-- Copyright (C) 2026 Aleksandr Irganov
-- SPDX-License-Identifier: GPL-2.0-only

package body Schild_Net_Bytes with SPARK_Mode => On is

   function U16_Of (B : Byte_Array; Off : Byte_Index) return Unsigned_16 is
   begin
      return Shift_Left (Unsigned_16 (B (Off)), 8) or Unsigned_16 (B (Off + 1));
   end U16_Of;

   function U32_Of (B : Byte_Array; Off : Byte_Index) return Unsigned_32 is
   begin
      return Shift_Left (Unsigned_32 (B (Off)), 24)
             or Shift_Left (Unsigned_32 (B (Off + 1)), 16)
             or Shift_Left (Unsigned_32 (B (Off + 2)), 8)
             or Unsigned_32 (B (Off + 3));
   end U32_Of;

   procedure Put_U16 (B : in out Byte_Array; Off : Byte_Index; V : Unsigned_16) is
   begin
      B (Off)     := Unsigned_8 (Shift_Right (V, 8) and 16#FF#);
      B (Off + 1) := Unsigned_8 (V and 16#FF#);
   end Put_U16;

   procedure Put_U32 (B : in out Byte_Array; Off : Byte_Index; V : Unsigned_32) is
   begin
      B (Off)     := Unsigned_8 (Shift_Right (V, 24) and 16#FF#);
      B (Off + 1) := Unsigned_8 (Shift_Right (V, 16) and 16#FF#);
      B (Off + 2) := Unsigned_8 (Shift_Right (V, 8) and 16#FF#);
      B (Off + 3) := Unsigned_8 (V and 16#FF#);
   end Put_U32;

end Schild_Net_Bytes;
