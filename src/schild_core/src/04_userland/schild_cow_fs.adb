-- Copyright (C) 2026 Aleksandr Irganov
-- SPDX-License-Identifier: GPL-2.0-only

package body Schild_CoW_Fs with SPARK_Mode => Off is

   Next_Free : Unsigned_8 := 2;   -- blocks 0/1 are the root slots A/B

   procedure Allocate (Block : out Unsigned_8; Success : out Boolean) is
   begin
      if Next_Free = 0 then       -- wrapped past 255: block space exhausted
         Block := 0;
         Success := False;
      else
         Block := Next_Free;
         Next_Free := Next_Free + 1;
         Success := True;
      end if;
   end Allocate;

end Schild_CoW_Fs;
