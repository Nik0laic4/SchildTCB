-- Copyright (C) 2026 Aleksandr Irganov
-- SPDX-License-Identifier: GPL-2.0-only

-- =============================================================================
-- Schild TCB -- proved seL4 MMIO "mechanism" slice (AArch64 root task).
--
-- Extracts the SPARK-visible part of sel4_mmio.c: the retype/map/cache-
-- maintenance mechanism (UntypedRetype / ARMPageMap / dc civac), leaving the
-- GENET device/driver logic (bootinfo scan, slot-allocator state, cap slot
-- bookkeeping) as trusted off-ledger C seams.
--
-- CONTRACT BOUNDARY (honest seam): the four subprograms below carry the
-- strongest statements SPARK can prove about the syscall seam:
--   * Page_Clean / Page_Invalidate  -> Result = 0 (deterministic return; the
--     dc civac side effect is the trusted seam).
--   * Map_Mmio_4k                  -> Result = 0 or Result = Vaddr (the return
--     convention: 0 = failure, the mapped VA = success).  A non-zero seL4
--     label from any retype/map aborts the whole sequence.
--   * Alloc_Dma_2m                 -> Result = 0 or Result = Seam_Dma_Paddr
--     (the DMA frame's physical base is read from the bootinfo untyped
--     descriptor, so its VALUE is the seam's return; SPARK can only pin the
--     result to the seam function, not to a concrete address).
-- No `pragma Assume` / `Post => True` is used: every postcondition is a
-- non-tautological statement that the body discharges.
-- =============================================================================

with Interfaces; use Interfaces;

package Schild_MMIO_Ops with SPARK_Mode => On is

   subtype Word is Unsigned_64;

   --  seL4 ABI constants (platform-neutral, identical on x86_64 / AArch64).
   Small_Page_Size  : constant Word := 16#1000#;      -- 4 KiB small page
   Large_Page_Size  : constant Word := 16#20_0000#;   -- 2 MiB large page
   Small_Page_Count : constant      := 16;            -- 16 x 4 KiB = 64 KiB map

   ---------------------------------------------------------------------------
   --  Trusted seL4 seams (off-ledger C, sel4_mmio.c).  Declared Global => null:
   --  SPARK sees no state and cannot reason about the returned values or side
   --  effects, which is exactly the boundary.  Their bodies are the C shims.
   ---------------------------------------------------------------------------

   --  One seL4_Call (svc #0).  Dest..Mr3 are the x0..x5 register arguments;
   --  Ec0/Mr4/Mr5 are the IPC-buffer extras (EC[0], MR[4], MR[5]) written by
   --  the C shim before the syscall.  Returns the raw reply message-info word
   --  (its label is the error code, 0 = success).
   function Seam_Invoke
     (Dest, Info, Mr0, Mr1, Mr2, Mr3, Ec0, Mr4, Mr5 : Word) return Word
     with Import, Convention => C, External_Name => "schild_mmio_invoke",
          Global => null;

   --  Data-cache maintenance (dc civac over the VA range) + dsb sy.
   procedure Seam_Cache_Maint (Start, End_Addr : Word)
     with Import, Convention => C,
          External_Name => "schild_mmio_cache_maint_va_range",
          Global => null;

   --  The SMP invocation-label shift (the C global g_label_shift: 0 non-SMP,
   --  1 SMP).  ARMPageMap's label (40) sits above 14, so it is shifted.
   function Seam_Label_Shift return Word
     with Import, Convention => C, External_Name => "schild_mmio_label_shift",
          Global => null;

   --  Map_Mmio_4k driver-logic seam: init (label shift / IPC buffer / slot
   --  allocator), locate the device untyped covering Phys, advance its free
   --  pointer past the leading chunks and retype the skip UntypedObjects.  On
   --  Ok, Untyped is the untyped cap and Slot_Base the first target slot for
   --  the 16 small pages (a non-Ok result has already rolled the allocator
   --  back).
   procedure Seam_Map4k_Prepare
     (Phys : Word; Untyped, Slot_Base : out Word; Ok : out Boolean)
     with Import, Convention => C, External_Name => "schild_mmio_map4k_prepare",
          Global => null;

   --  Map_Mmio_4k driver-logic seam: save the 16 mapped caps to the GENET cap
   --  ring and advance the device-untyped free pointer + slot allocator.
   procedure Seam_Map4k_Commit (Untyped, Phys, Slot_Base : Word)
     with Import, Convention => C, External_Name => "schild_mmio_map4k_commit",
          Global => null;

   --  Map_Mmio_4k driver-logic seam: roll the slot allocator back on failure.
   procedure Seam_Map4k_Abort
     with Import, Convention => C, External_Name => "schild_mmio_map4k_abort",
          Global => null;

   --  Alloc_Dma_2m driver-logic seam: find a free RAM untyped (>= 2 MiB), mark
   --  it used and allocate the target cap slot.
   procedure Seam_Dma_Setup (Untyped, Target_Slot : out Word; Ok : out Boolean)
     with Import, Convention => C, External_Name => "schild_mmio_dma_setup",
          Global => null;

   --  Alloc_Dma_2m driver-logic seam: record the DMA-frame cap slot
   --  (dma_page_cap = Target_Slot).
   procedure Seam_Dma_Commit (Target_Slot : Word)
     with Import, Convention => C, External_Name => "schild_set_dma_cap",
          Global => null;

   --  Alloc_Dma_2m driver-logic seam: the DMA frame's physical base address,
   --  read from the bootinfo untyped descriptor chosen by Seam_Dma_Setup.
   function Seam_Dma_Paddr return Word
     with Import, Convention => C, External_Name => "schild_mmio_dma_paddr",
          Global => null;

   ---------------------------------------------------------------------------
   --  Proved slice (the four sel4_mmio.c entry points, mirrored).
   ---------------------------------------------------------------------------

   --  Cache-maintain the VA range [Start, End) by data-cache line.  Always
   --  reports success; the dc civac side effect is the trusted seam.
   procedure Page_Clean (Start, End_Addr : Word; Result : out Word)
     with Pre  => Start <= End_Addr,
          Post => Result = 0;

   --  Data-cache invalidate over [Start, End); same mechanism (dc civac) —
   --  the historical C body does NOT touch the instruction cache, so the name
   --  mirrors the code, not the name's literal reading.
   procedure Page_Invalidate (Start, End_Addr : Word; Result : out Word)
     with Pre  => Start <= End_Addr,
          Post => Result = 0;

   --  Retype 16 x 4 KiB small pages out of the device untyped covering Phys
   --  and map each at Vaddr..Vaddr+0xffff.  Result is the mapped VA on full
   --  success and 0 when the prepare, any retype, or any map fails.
   procedure Map_Mmio_4k (Phys, Vaddr : Word; Result : out Word)
     with Pre  => Phys mod Small_Page_Size = 0
                  and Vaddr mod Small_Page_Size = 0,
          Post => Result = 0 or Result = Vaddr;

   --  Retype one 2 MiB large page out of a free RAM untyped and map it at
   --  Vaddr (cached or device).  Result is 0 on failure, else the DMA frame's
   --  physical base (the seam's return).
   procedure Alloc_Dma_2m (Vaddr, Cached : Word; Result : out Word)
     with Pre  => Vaddr mod Large_Page_Size = 0
                  and (Cached = 0 or Cached = 1),
          Post => Result = 0 or Result = Seam_Dma_Paddr;

end Schild_MMIO_Ops;
