-- Copyright (C) 2026 Aleksandr Irganov
-- SPDX-License-Identifier: GPL-2.0-only

-- =============================================================================
-- T580 (x86_64) platform constants (R3).
--
-- The single legal place for these values; consumers read them instead of
-- hardcoding magic numbers.  The interface (names + types) is identical to the
-- Pi 4 spec so consumers are platform-neutral; only the values differ.
-- =============================================================================

with Interfaces; use Interfaces;

package Schild_Platform_Config with SPARK_Mode => On is

   subtype Word is Interfaces.Unsigned_64;

   --  Debug console UART base (16550 COM1).
   UART_Base : constant Word := 16#03F8#;

   --  Network device MMIO base.  0 means "PCI-discovered" (the e1000e BAR is
   --  read at runtime, not fixed).
   NIC_MMIO_Base : constant Word := 0;

   --  Non-coherent DMA region base (the e1000e RX/TX buffers).
   DMA_Base : constant Word := 16#17C0_0000#;

   --  Loader scratch virtual address (inside the root VSpace PT window).
   Scratch_VA : constant Word := 16#580000#;

end Schild_Platform_Config;
