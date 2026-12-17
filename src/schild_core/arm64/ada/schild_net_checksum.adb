-- Copyright (C) 2026 Aleksandr Irganov
-- SPDX-License-Identifier: GPL-2.0-only

package body Schild_Net_Checksum with SPARK_Mode => On is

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

   function Checksum_Inet (B : Byte_Array; First, Last : Byte_Index)
     return Unsigned_16
   is
      Acc : Unsigned_32 := 0;
   begin
      if First > Last then
         return not Fold (0);
      end if;

      declare
         Len : constant Inet_Len := Last - First + 1;  -- >= 1 here
         W   : Inet_Len := 0;                          -- words consumed
         Rest : Inet_Len := Len;                        -- bytes remaining
      begin
         while Rest > 1 loop
            pragma Loop_Invariant
              (Acc + Inet_Sum_Spec (B, First + 2 * W, Rest) =
                 Inet_Sum_Spec (B, First, Len));
            pragma Loop_Invariant (2 * W + Rest = Len);
            pragma Loop_Variant (Decreases => Rest);
            Acc := Acc + Unsigned_32 (U16_Of (B, First + 2 * W));
            W := W + 1;
            Rest := Rest - 2;
         end loop;

         if Rest = 1 then
            Acc := Acc + Shift_Left (Unsigned_32 (B (First + 2 * W)), 8);
         end if;

         return not Fold (Acc);
      end;
   end Checksum_Inet;

end Schild_Net_Checksum;
