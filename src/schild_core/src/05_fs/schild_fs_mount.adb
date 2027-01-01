-- Copyright (C) 2026 Aleksandr Irganov
-- SPDX-License-Identifier: GPL-2.0-only

package body Schild_Fs_Mount with SPARK_Mode => On is

   function Decode_Generation (S : Sector) return Generation is
   begin
      return Generation (
        Shift_Left (Unsigned_64 (S (1)), 56) or
        Shift_Left (Unsigned_64 (S (2)), 48) or
        Shift_Left (Unsigned_64 (S (3)), 40) or
        Shift_Left (Unsigned_64 (S (4)), 32) or
        Shift_Left (Unsigned_64 (S (5)), 24) or
        Shift_Left (Unsigned_64 (S (6)), 16) or
        Shift_Left (Unsigned_64 (S (7)), 8) or
        Unsigned_64 (S (8)));
   end Decode_Generation;

   function Mount (D : Durable_State) return Root_Slot is
      A_Ok  : constant Boolean    := Is_Valid (D.Content (Root_A_Block));
      B_Ok  : constant Boolean    := Is_Valid (D.Content (Root_B_Block));
      A_Gen : constant Generation := Decode_Generation (D.Content (Root_A_Block));
      B_Gen : constant Generation := Decode_Generation (D.Content (Root_B_Block));
   begin
      if A_Ok and then (not B_Ok or else A_Gen >= B_Gen) then
         return A;
      else
         return B;
      end if;
   end Mount;

end Schild_Fs_Mount;
