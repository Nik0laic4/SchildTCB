-- Copyright (C) 2026 Aleksandr Irganov
-- SPDX-License-Identifier: GPL-2.0-only

-- =============================================================================
-- Pi 4 (AArch64) platform constants (R3).
--
-- The single legal place for these values; consumers read them instead of
-- hardcoding magic numbers.  The interface (names + types) is identical to the
-- T580 spec so consumers are platform-neutral; only the values differ.
-- =============================================================================

with Interfaces; use Interfaces;

package Schild_Platform_Config with SPARK_Mode => On is

   subtype Word is Interfaces.Unsigned_64;

   --  Debug console UART base (PL011).
   UART_Base : constant Word := 16#0900_0000#;

   --  Network device MMIO base (the GENET).
   NIC_MMIO_Base : constant Word := 16#FD58_0000#;

   --  Non-coherent DMA region base (the GENET RX/TX buffers, 2 MiB).
   DMA_Base : constant Word := 16#0080_0000#;

   --  Loader scratch virtual address (inside the root VSpace PT window).
   Scratch_VA : constant Word := 16#580000#;

end Schild_Platform_Config;
