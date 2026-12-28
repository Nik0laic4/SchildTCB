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

   --  End of the root-task image/.bss, exposed by the C shim schild_image_end
   --  (reads the linker _end symbol set in rt_linker.ld).  Device MMIO VAs
   --  (HPET/LAPIC/BootInfo) are derived from it so they can never collide with
   --  the growing root-task image/.bss.
   function Image_End return Word
     with Import, Convention => C, External_Name => "schild_image_end", Global => null;

   --  Device MMIO VAs, derived from Image_End by the C shim (message_info.c),
   --  so they can never collide with the growing root-task image/.bss.  They
   --  are imported as C functions: a constant whose initializer is a function
   --  call is a deferred constant in Ada and would force a package body plus
   --  explicit link wiring into every binary that elaborates this package.
   --  The layout (in C) is: Hpet=base, Lapic=base+0x1000, BootInfo=base+0x2000,
   --  BootInfo2=base+0x3000, where base = round_up(Image_End, 4K).
   function Hpet_VA      return Word
     with Import, Convention => C, External_Name => "schild_hpet_va", Global => null;
   function Lapic_VA     return Word
     with Import, Convention => C, External_Name => "schild_lapic_va", Global => null;
   function BootInfo_VA  return Word
     with Import, Convention => C, External_Name => "schild_bootinfo_va", Global => null;
   function BootInfo2_VA return Word
     with Import, Convention => C, External_Name => "schild_bootinfo2_va", Global => null;

end Schild_Platform_Config;
