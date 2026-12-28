-- Copyright (C) 2026 Aleksandr Irganov
-- SPDX-License-Identifier: GPL-2.0-only

-- Thin C-visible wrapper around the proved Schild_MMIO_Ops mechanism slice.
-- The proved package exposes `out`-parameter procedures; this package is
-- SPARK_Mode => Off because the procedure->function return conversion and the
-- C export are trusted shims (same boundary as schild_net_core_c /
-- schild_ipc_mr_c).  The C wrappers in sel4_mmio.c call these symbols.

with Interfaces; use Interfaces;

package Schild_MMIO_Ops_C with SPARK_Mode => Off is

   function Map_4k (Phys, Vaddr : Unsigned_64) return Unsigned_64
     with Export, Convention => C, External_Name => "schild_mmio_map_4k";

   function Alloc_Dma_2m (Vaddr, Cached : Unsigned_64) return Unsigned_64
     with Export, Convention => C, External_Name => "schild_mmio_alloc_dma_2m";

   function Page_Clean (Start, End_Addr : Unsigned_64) return Unsigned_64
     with Export, Convention => C, External_Name => "schild_mmio_page_clean";

   function Page_Invalidate (Start, End_Addr : Unsigned_64) return Unsigned_64
     with Export, Convention => C,
          External_Name => "schild_mmio_page_invalidate";

end Schild_MMIO_Ops_C;
