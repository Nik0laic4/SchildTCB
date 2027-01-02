-- Copyright (C) 2026 Aleksandr Irganov
-- SPDX-License-Identifier: GPL-2.0-only

package body Schild_Crc32 with SPARK_Mode => On is

   function Step (Crc : Unsigned_32; Byte : Unsigned_8) return Unsigned_32 is
      C : Unsigned_32 := Crc xor Unsigned_32 (Byte);
   begin
      for J in 1 .. 8 loop
         if (C and 1) = 1 then
            C := Shift_Right (C, 1) xor 16#EDB8_8320#;
         else
            C := Shift_Right (C, 1);
         end if;
      end loop;
      return C;
   end Step;

   function State (Data : Block_Buf; Len : Natural) return Unsigned_32 is
     (if Len = 0 then 16#FFFF_FFFF#
      else Step (State (Data, Len - 1), Data (Len - 1)));

   function CRC32 (Data : Block_Buf; Len : Natural) return Unsigned_32 is
      Crc : Unsigned_32 := 16#FFFF_FFFF#;
   begin
      for I in 0 .. Len - 1 loop
         pragma Loop_Invariant (Crc = State (Data, I));
         Crc := Step (Crc, Data (I));
      end loop;
      return not Crc;
   end CRC32;

   -- Ghost: State (A, Len) = State (B, Len) by induction over Len.
   procedure State_Prefix_Frame (A, B : Block_Buf; Len : Natural)
     with Ghost,
          Pre  => Len <= 512 and then
                  (for all I in 0 .. Len - 1 => A (I) = B (I)),
          Post => State (A, Len) = State (B, Len),
          Subprogram_Variant => (Decreases => Len) is
   begin
      if Len > 0 then
         State_Prefix_Frame (A, B, Len - 1);
         pragma Assert (A (Len - 1) = B (Len - 1));
      end if;
      pragma Assert (State (A, Len) = State (B, Len));
   end State_Prefix_Frame;

   procedure CRC32_Prefix_Frame (A, B : Block_Buf; Len : Natural) is
   begin
      State_Prefix_Frame (A, B, Len);
   end CRC32_Prefix_Frame;

end Schild_Crc32;
