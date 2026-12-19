-- Copyright (C) 2026 Aleksandr Irganov
-- SPDX-License-Identifier: GPL-2.0-only

-- GENET-HLR-15: R15 liveness -- the periodic maintenance heartbeat + deadline.
--
-- The root task waits for the GENET child's result notification with a
-- deadline: the ARM generic timer (PPI 30) fires every 10 ms, and on each
-- tick the proved `Advance` moves the heartbeat.  Once the heartbeat reaches
-- `Deadline_Ticks`, the deadline is exceeded and the root recovers (the child
-- is assumed hung).  The C mechanism (`genet_maintenance_cycle`) calls these
-- exported subprograms; this package is the proved model of the state.

with Interfaces; use Interfaces;

package Schild_Maintenance with SPARK_Mode => On is

   subtype Tick_Count is Unsigned_32;

   --  The maintenance deadline: this many ticks before the child is assumed
   --  hung and the root recovers.  3000 ticks @ 10 ms = 30 s (enough for the
   --  full GENET flow -- ARP/DHCP/download/serve -- plus the host's curl).
   Deadline_Ticks : constant Tick_Count := 3000;

   --  One maintenance tick: advance the heartbeat.  The C mechanism calls this
   --  on every ARM-generic-timer interrupt; the Pre guards against overflow.
   procedure Advance (Ticks : in out Tick_Count)
     with Pre  => Ticks < Deadline_Ticks,
          Post => Ticks = Ticks'Old + 1,
          Export, Convention => C, External_Name => "schild_maintenance_advance";

   --  Whether the deadline is exceeded (the child did not signal in time).
   --  Returns 1 iff Ticks >= Deadline_Ticks; 0 otherwise (C-visible).
   function Deadline_Exceeded (Ticks : Tick_Count) return Unsigned_32
     with Post => (Deadline_Exceeded'Result = 1) = (Ticks >= Deadline_Ticks),
          Export, Convention => C,
          External_Name => "schild_maintenance_deadline_exceeded";

end Schild_Maintenance;
