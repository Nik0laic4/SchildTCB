-- Copyright (C) 2026 Aleksandr Irganov
-- SPDX-License-Identifier: GPL-2.0-only

package body Schild_IPC_MR with SPARK_Mode => On is

   procedure Set_MR (W : in out MR_Window; N : MR_Index; V : Word) is
   begin
      W (N) := V;
   end Set_MR;

   procedure Set_Extra (W : in out MR_Window; N : MR_Index; V : Word) is
   begin
      W (N) := V;
   end Set_Extra;

end Schild_IPC_MR;
