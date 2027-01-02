-- Copyright (C) 2026 Aleksandr Irganov
-- SPDX-License-Identifier: GPL-2.0-only

package body Schild_Fs_Mount with SPARK_Mode => On is

   function Mount (D : Durable_State) return Root_Slot is
   begin
      return Mount_Choose (D.Content (Root_A_Block), D.Content (Root_B_Block));
   end Mount;

end Schild_Fs_Mount;
