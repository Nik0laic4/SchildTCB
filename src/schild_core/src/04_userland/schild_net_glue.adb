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

end Schild_Net_Glue;
