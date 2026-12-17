-- Copyright (C) 2026 Aleksandr Irganov
-- SPDX-License-Identifier: GPL-2.0-only

package body Schild_Net_Checksum with SPARK_Mode => On is

   function Fold (S : Unsigned_32) return Unsigned_16 is
      T : Unsigned_32 := (S and 16#FFFF#) + Shift_Right (S, 16);
   begin
      T := (T and 16#FFFF#) + Shift_Right (T, 16);
      return Unsigned_16 (T and 16#FFFF#);
   end Fold;

   function Checksum (B : Byte_Array; Off : Byte_Index; N : Word_Count)
     return Unsigned_16
   is
      Acc : Unsigned_32 := 0;
   begin
      for I in 1 .. N loop
         pragma Loop_Invariant (Acc = Raw_Sum_Spec (B, Off, I - 1));
         Acc := Acc + Unsigned_32 (U16_Of (B, Off + 2 * (I - 1)));
      end loop;
      return not Fold (Acc);
   end Checksum;

   function Ipv4_Header_Checksum (B : Byte_Array) return Unsigned_16 is
   begin
      return Checksum (B, 0, 10);
   end Ipv4_Header_Checksum;

end Schild_Net_Checksum;
