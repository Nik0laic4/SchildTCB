-- Copyright (C) 2026 Aleksandr Irganov
-- SPDX-License-Identifier: GPL-2.0-only

-- x86_64 (T580) DMA-sync body: the cache is coherent with DMA (IOMMU/VT-d),
-- so both directions are no-ops.

package body Schild_DMA_HAL with SPARK_Mode => Off is

   procedure Sync_For_Device (Start, Last : Word) is
      pragma Unreferenced (Start, Last);
   begin
      null;
   end Sync_For_Device;

   procedure Sync_For_CPU (Start, Last : Word) is
      pragma Unreferenced (Start, Last);
   begin
      null;
   end Sync_For_CPU;

end Schild_DMA_HAL;
