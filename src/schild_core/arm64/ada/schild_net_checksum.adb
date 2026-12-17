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

   function Checksum_Pseudo (Src_Ip, Dst_Ip : IPv4_Address;
                             Proto : Unsigned_8;
                             Payload : Byte_Array;
                             First, Last : Byte_Index) return Unsigned_16
   is
      Len  : constant Inet_Len := Last - First + 1;  -- 0 for empty
      Sum  : Unsigned_32;
      W    : Inet_Len := 0;
      Rest : Inet_Len := Len;
   begin
      --  Pseudo-header: src/dst IP (two 16-bit words each), proto, length.
      Sum := Unsigned_32 (Shift_Left (Unsigned_16 (Src_Ip (0)), 8)
                          or Unsigned_16 (Src_Ip (1)))
           + Unsigned_32 (Shift_Left (Unsigned_16 (Src_Ip (2)), 8)
                          or Unsigned_16 (Src_Ip (3)))
           + Unsigned_32 (Shift_Left (Unsigned_16 (Dst_Ip (0)), 8)
                          or Unsigned_16 (Dst_Ip (1)))
           + Unsigned_32 (Shift_Left (Unsigned_16 (Dst_Ip (2)), 8)
                          or Unsigned_16 (Dst_Ip (3)))
           + Unsigned_32 (Proto)
           + Unsigned_32 (Len);

      while Rest > 1 loop
         pragma Loop_Invariant
           (Sum + Inet_Sum_Spec (Payload, First + 2 * W, Rest) =
              Pseudo_Sum_Spec (Src_Ip, Dst_Ip, Proto, Payload, First, Last));
         pragma Loop_Invariant (2 * W + Rest = Len);
         pragma Loop_Variant (Decreases => Rest);
         Sum := Sum + Unsigned_32 (U16_Of (Payload, First + 2 * W));
         W := W + 1;
         Rest := Rest - 2;
      end loop;

      if Rest = 1 then
         Sum := Sum + Shift_Left (Unsigned_32 (Payload (First + 2 * W)), 8);
      end if;

      return not Fold (Sum);
   end Checksum_Pseudo;

end Schild_Net_Checksum;
