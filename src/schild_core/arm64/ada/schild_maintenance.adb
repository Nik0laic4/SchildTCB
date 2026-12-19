-- Copyright (C) 2026 Aleksandr Irganov
-- SPDX-License-Identifier: GPL-2.0-only

package body Schild_Maintenance with SPARK_Mode => On is

   procedure Advance (Ticks : in out Tick_Count) is
   begin
      Ticks := Ticks + 1;
   end Advance;

   function Deadline_Exceeded (Ticks : Tick_Count) return Unsigned_32 is
   begin
      return (if Ticks >= Deadline_Ticks then 1 else 0);
   end Deadline_Exceeded;

end Schild_Maintenance;
