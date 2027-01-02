-- Copyright (C) 2026 Aleksandr Irganov
-- SPDX-License-Identifier: GPL-2.0-only

package body Schild_Crc32 with SPARK_Mode => On is

   function CRC32 (Data : Block_Buf; Len : Natural) return Unsigned_32 is
      Crc : Unsigned_32 := 16#FFFF_FFFF#;
   begin
      for I in 0 .. Len - 1 loop
         Crc := Crc xor Unsigned_32 (Data (I));
         for J in 1 .. 8 loop
            if (Crc and 1) = 1 then
               Crc := Shift_Right (Crc, 1) xor 16#EDB8_8320#;
            else
               Crc := Shift_Right (Crc, 1);
            end if;
         end loop;
      end loop;
      return not Crc;
   end CRC32;

end Schild_Crc32;
