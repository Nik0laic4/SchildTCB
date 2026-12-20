-- Copyright (C) 2026 Aleksandr Irganov
-- SPDX-License-Identifier: GPL-2.0-only

-- =============================================================================
-- Schild TCB -- HAL DMA cache-synchronization (принцип 2: не прятать кэш/DMA).
--
-- x86_64 DMA is coherent (IOMMU/VT-d), so the body is empty.  ARM64 (GENET) is
-- non-coherent, so the body performs the clean/invalidate.  The direction is
-- explicit so callers never hide the memory-ordering requirement behind a
-- "generic" flush.
-- =============================================================================

with Interfaces; use Interfaces;

package Schild_DMA_HAL with SPARK_Mode => On is

   subtype Word is Interfaces.Unsigned_64;

   --  CPU -> device: make a CPU-written buffer in [Start, Last) visible to the
   --  device (write-back / clean).
   procedure Sync_For_Device (Start, Last : Word)
     with Global => null,
          Pre => Start <= Last;

   --  device -> CPU: invalidate [Start, Last) so the next CPU read sees the
   --  device-written data.
   procedure Sync_For_CPU (Start, Last : Word)
     with Global => null,
          Pre => Start <= Last;

end Schild_DMA_HAL;
