-- Copyright (C) 2026 Aleksandr Irganov
-- SPDX-License-Identifier: GPL-2.0-only

-- Shared CSpace layout constants (daemons + root task).  Every daemon runs in
-- its own 16-slot CNode; this package names the fixed slots so neither the
-- root task nor the daemons hard-code the indices.
with Interfaces; use Interfaces;

package Schild_CSpace_Layout with SPARK_Mode => On is

   --  Domain CNode (16 slots) layout:
   --    slot 1 = endpoint, slot 2 = ping notification, slot 3 = reply,
   --    slot 4 = minted Service_EP (R15 passive server; badge = epoch | bit 63).
   EP_Cn         : constant Unsigned_64 := 1;
   Ping_Ntfn_Cn  : constant Unsigned_64 := 2;
   Reply_Cn      : constant Unsigned_64 := 3;
   Service_EP_Cn : constant Unsigned_64 := 4;

   CSpace_Bits   : constant Unsigned_64 := 4;  -- 16 slots

end Schild_CSpace_Layout;
