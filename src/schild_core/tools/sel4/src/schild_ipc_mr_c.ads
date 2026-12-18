-- Copyright (C) 2026 Aleksandr Irganov
-- SPDX-License-Identifier: GPL-2.0-only

-- C-visible wrapper around the proved Schild_IPC_MR packer (P5, C-врезка).
-- The C IPC shims call these instead of the raw b[MR_BASE+n]=v stores; the
-- proved Schild_IPC_MR body does the bounded window write with a frame
-- contract.  This package is Off: the System.Address -> MR_Window conversion
-- is the trusted seam (same boundary as schild_net_core_c).

with System;
with Interfaces; use Interfaces;

package Schild_IPC_MR_C with SPARK_Mode => Off is

   procedure Set_MR (W : System.Address; N : Integer; V : Unsigned_64)
     with Export, Convention => C, External_Name => "schild_set_mr";

   procedure Set_Extra (W : System.Address; N : Integer; V : Unsigned_64)
     with Export, Convention => C, External_Name => "schild_set_extra";

end Schild_IPC_MR_C;
