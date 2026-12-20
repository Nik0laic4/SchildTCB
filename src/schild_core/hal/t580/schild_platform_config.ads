-- Copyright (C) 2026 Aleksandr Irganov
-- SPDX-License-Identifier: GPL-2.0-only

-- =============================================================================
-- T580 (x86_64) platform constants (R3).
--
-- The single legal place for these values; consumers read them instead of
-- hardcoding magic numbers.  The interface (names + types) is identical to the
-- Pi 4 spec so consumers are platform-neutral; only the values differ.
-- Deliberately minimal (anti-leaky-abstraction): only constants that genuinely
-- coincide on both platforms.  Platform-specific mechanisms (NIC MMIO discovery,
-- DMA offset) stay as trusted seams in their own tree.
-- =============================================================================

with Interfaces; use Interfaces;

package Schild_Platform_Config with SPARK_Mode => On is

   subtype Word is Interfaces.Unsigned_64;

   --  Debug console UART base (16550 COM1).
   UART_Base : constant Word := 16#03F8#;

   --  Loader scratch virtual address (inside the root VSpace PT window).
   Scratch_VA : constant Word := 16#580000#;

end Schild_Platform_Config;
