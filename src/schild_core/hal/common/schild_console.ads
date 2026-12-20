-- Copyright (C) 2026 Aleksandr Irganov
-- SPDX-License-Identifier: GPL-2.0-only

-- =============================================================================
-- Schild TCB -- HAL console abstraction (R1/R2).
--
-- One specification, platform bodies.  The spec is SPARK_Mode => On with only
-- Global => null contracts, so proved code can call it; the bodies are
-- SPARK_Mode => Off (MMIO / syscall console is trusted mechanism, not a proof
-- target).  The build selects the body by -aI order: hal/t580 for the x86
-- 16550, hal/pi4 for the PL011.
-- =============================================================================

package Schild_Console with SPARK_Mode => On is

   --  One-time console setup (baud / line control where the device needs it).
   procedure Init
     with Global => null;

   --  Emit one byte, blocking on the device back-pressure.
   procedure Put (C : Character)
     with Global => null;

   --  Emit a string followed by CR/LF.
   procedure Put_Line (S : String)
     with Global => null;

   --  Wait until previously written bytes are visible on the wire.
   procedure Flush
     with Global => null;

end Schild_Console;
