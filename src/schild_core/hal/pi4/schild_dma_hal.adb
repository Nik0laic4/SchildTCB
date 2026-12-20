-- Copyright (C) 2026 Aleksandr Irganov
-- SPDX-License-Identifier: GPL-2.0-only

-- AArch64 (Pi 4 / GENET) DMA-sync body: the device is non-coherent, so the
-- buffers must be cleaned/invalidated explicitly.  Reuses the existing
-- sel4_mmio.c page_clean/page_invalidate (dc civac — clean+invalidate is safe
-- for both directions per the GENET dossier; the RX buffers are never
-- CPU-written, so the "clean" half is a no-op there).

package body Schild_DMA_HAL with SPARK_Mode => Off is

   procedure Page_Clean (Start, Last : Word);
   pragma Import (C, Page_Clean, "page_clean");

   procedure Page_Invalidate (Start, Last : Word);
   pragma Import (C, Page_Invalidate, "page_invalidate");

   procedure Sync_For_Device (Start, Last : Word) is
   begin
      Page_Clean (Start, Last);
   end Sync_For_Device;

   procedure Sync_For_CPU (Start, Last : Word) is
   begin
      Page_Invalidate (Start, Last);
   end Sync_For_CPU;

end Schild_DMA_HAL;
