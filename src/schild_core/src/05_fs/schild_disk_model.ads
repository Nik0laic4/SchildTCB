-- Copyright (C) 2026 Aleksandr Irganov
-- SPDX-License-Identifier: GPL-2.0-only

-- Schild TCB — FS v1: abstract disk model (track A).
--
-- This is the TRUSTED seam the crash-consistency proof (P1) reasons against.
-- The axioms D1-D4 are the Post-conditions here, NOT theorems: they are the
-- abstraction of the NVMe device behaviour.  The crash-injection witness is
-- PLANNED (QEMU power-cut harness), not yet run; only AWUN/AWUPF=0 is measured
-- on T580 (see SchildTCB_FS_v1_plan.md section 2).
--
-- Two-layer state models the write-back cache directly:
--   * Durable  — survives Crash (the medium);
--   * Volatile — pending writes (the cache), lost or reordered on Crash.
--
-- D1 (write may be lost/torn): Write puts the block into the volatile cache and
--     leaves its validity UNCONSTRAINED — a write may be torn (Valid = False).
-- D2 (flush = durable):      Flush promotes every pending write to the durable
--     layer in one atomic step.
-- D3 (no order without flush): the volatile layer is a set, not a sequence.
-- D4 (torn detected by checksum): Read reports Valid; the FS maps "checksum
--     matches" onto Valid.

with Interfaces; use Interfaces;

package Schild_Disk_Model with SPARK_Mode => On is

   -- Physical constants. Block_Count is a FORMAT placeholder; the real value
   -- is fixed at format time (SchildTCB_FS_v1_plan.md, appendix C).
   Block_Size  : constant := 512;
   -- Format decision (2027-01-01): 256 blocks = the 8-bit pointer space
   -- (Children_Of / Decode_Tree_Root read single bytes, 0..255).  The full
   -- 10-bit tree root (0..1023) is a follow-up for more capacity.
   Block_Count : constant := 256;
   type Block_Index is range 0 .. Block_Count - 1;
   type Sector     is array (0 .. Block_Size - 1) of Unsigned_8;

   type Sector_Array  is array (Block_Index) of Sector;
   type Boolean_Array is array (Block_Index) of Boolean;

   -- Durable layer: per-block content + "not torn" flag (D4).
   type Durable_State is record
      Content : Sector_Array;
      Valid   : Boolean_Array;
   end record;

   -- Volatile write-back cache (D1/D3).
   type Volatile_State is record
      Pending       : Boolean_Array;
      Pending_Data  : Sector_Array;
      Pending_Valid : Boolean_Array;  -- may be torn
   end record;

   type Disk_State is record
      Durable  : Durable_State;
      Volatile : Volatile_State;
   end record;

   -- D4: read reports the durable content and its validity (a torn block reads
   -- as invalid; the FS maps this onto its checksum check).
   procedure Read
     (D : in     Disk_State;
      I : in     Block_Index;
      B :    out Sector;
      Ok :    out Boolean)
   with Post => B = D.Durable.Content (I) and Ok = D.Durable.Valid (I);

   -- D1: write goes to the volatile cache; the durable layer is untouched, and
   -- the write's validity is deliberately left unconstrained (it may be torn).
   procedure Write
     (D : in out Disk_State;
      I : in     Block_Index;
      B : in     Sector)
   with Post => D.Volatile.Pending (I)
     and D.Volatile.Pending_Data (I) = B
     and D.Durable = D'Old.Durable
     and (for all J in Block_Index =>
            (if J /= I then D.Volatile.Pending (J) = D'Old.Volatile.Pending (J)
             and D.Volatile.Pending_Data (J) = D'Old.Volatile.Pending_Data (J)
             and D.Volatile.Pending_Valid (J) = D'Old.Volatile.Pending_Valid (J)));

   -- D2: flush promotes every pending write to the durable layer in one atomic
   -- step and clears the cache.
   procedure Flush (D : in out Disk_State)
   with Post =>
     (for all I in Block_Index =>
        (if D'Old.Volatile.Pending (I)
         then D.Durable.Content (I) = D'Old.Volatile.Pending_Data (I)
           and D.Durable.Valid (I) = D'Old.Volatile.Pending_Valid (I)
         else D.Durable.Content (I) = D'Old.Durable.Content (I)
           and D.Durable.Valid (I) = D'Old.Durable.Valid (I)))
     and (for all I in Block_Index => not D.Volatile.Pending (I));

   -- D1: crash discards the volatile cache; the durable layer is unchanged.
   procedure Crash (D : in out Disk_State)
   with Post => D.Durable = D'Old.Durable
     and (for all I in Block_Index => not D.Volatile.Pending (I));

end Schild_Disk_Model;
