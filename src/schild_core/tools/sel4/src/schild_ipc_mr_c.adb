-- Copyright (C) 2026 Aleksandr Irganov
-- SPDX-License-Identifier: GPL-2.0-only

with Schild_IPC_MR; use Schild_IPC_MR;
with System.Address_To_Access_Conversions;

package body Schild_IPC_MR_C with SPARK_Mode => Off is

   package Cvt is new System.Address_To_Access_Conversions (MR_Window);

   procedure Set_MR (W : System.Address; N : Integer; V : Unsigned_64) is
   begin
      Schild_IPC_MR.Set_MR (Cvt.To_Pointer (W).all, MR_Index (N), V);
   end Set_MR;

   procedure Set_Extra (W : System.Address; N : Integer; V : Unsigned_64) is
   begin
      Schild_IPC_MR.Set_Extra (Cvt.To_Pointer (W).all, MR_Index (N), V);
   end Set_Extra;

end Schild_IPC_MR_C;
