-- Copyright (C) 2026 Aleksandr Irganov
-- SPDX-License-Identifier: GPL-2.0-only

-- Deterministic witness body of the abstract disk model: writes are never torn
-- (Pending_Valid => True).  This is the SIMPLEST implementation satisfying the
-- spec; the spec itself (D1-D4) is the trusted contract the P1 proof reasons
-- against, so the proof holds for ANY body — including a torn one.

package body Schild_Disk_Model with SPARK_Mode => On is

   procedure Read
     (D : in     Disk_State;
      I : in     Block_Index;
      B :    out Sector;
      Ok :    out Boolean)
   is
   begin
      B  := D.Durable.Content (I);
      Ok := D.Durable.Valid (I);
   end Read;

   procedure Write
     (D : in out Disk_State;
      I : in     Block_Index;
      B : in     Sector)
   is
   begin
      D.Volatile.Pending (I)       := True;
      D.Volatile.Pending_Data (I)  := B;
      D.Volatile.Pending_Valid (I) := True;  -- deterministic: never torn
   end Write;

   procedure Flush (D : in out Disk_State) is
      Old_D : constant Disk_State := D;
   begin
      for I in Block_Index loop
         pragma Loop_Invariant
           (for all J in Block_Index =>
              (if J < I then
                 D.Durable.Content (J) = (if Old_D.Volatile.Pending (J)
                                          then Old_D.Volatile.Pending_Data (J)
                                          else Old_D.Durable.Content (J))
                 and D.Durable.Valid (J) = (if Old_D.Volatile.Pending (J)
                                            then Old_D.Volatile.Pending_Valid (J)
                                            else Old_D.Durable.Valid (J))));
         if Old_D.Volatile.Pending (I) then
            D.Durable.Content (I) := Old_D.Volatile.Pending_Data (I);
            D.Durable.Valid (I)   := Old_D.Volatile.Pending_Valid (I);
         end if;
      end loop;
      D.Volatile.Pending := (others => False);
   end Flush;

   procedure Crash (D : in out Disk_State) is
   begin
      D.Volatile.Pending := (others => False);
   end Crash;

end Schild_Disk_Model;
