-- Copyright (C) 2026 Aleksandr Irganov
-- SPDX-License-Identifier: GPL-2.0-only

with Interfaces; use Interfaces;
with Schild_MMIO_Ops;

package body Schild_MMIO_Ops_C with SPARK_Mode => Off is

   function Map_4k (Phys, Vaddr : Unsigned_64) return Unsigned_64 is
      R : Unsigned_64;
   begin
      Schild_MMIO_Ops.Map_Mmio_4k (Phys, Vaddr, R);
      return R;
   end Map_4k;

   function Alloc_Dma_2m (Vaddr, Cached : Unsigned_64) return Unsigned_64 is
      R : Unsigned_64;
   begin
      Schild_MMIO_Ops.Alloc_Dma_2m (Vaddr, Cached, R);
      return R;
   end Alloc_Dma_2m;

   function Page_Clean (Start, End_Addr : Unsigned_64) return Unsigned_64 is
      R : Unsigned_64;
   begin
      Schild_MMIO_Ops.Page_Clean (Start, End_Addr, R);
      return R;
   end Page_Clean;

   function Page_Invalidate (Start, End_Addr : Unsigned_64) return Unsigned_64 is
      R : Unsigned_64;
   begin
      Schild_MMIO_Ops.Page_Invalidate (Start, End_Addr, R);
      return R;
   end Page_Invalidate;

end Schild_MMIO_Ops_C;
