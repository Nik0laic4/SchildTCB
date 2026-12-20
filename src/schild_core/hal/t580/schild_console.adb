-- Copyright (C) 2026 Aleksandr Irganov
-- SPDX-License-Identifier: GPL-2.0-only

-- x86 (T580) console body: the 16550 COM1 driver.

with Schild_Uart_Driver;

package body Schild_Console with SPARK_Mode => Off is

   procedure Init is
   begin
      Schild_Uart_Driver.Init_Uart;
   end Init;

   procedure Put (C : Character) is
   begin
      Schild_Uart_Driver.Put_Char (C);
   end Put;

   procedure Put_Line (S : String) is
   begin
      Schild_Uart_Driver.Put_Line (S);
   end Put_Line;

   procedure Flush is
   begin
      null;  --  16550 is write-through for the smoke test
   end Flush;

end Schild_Console;
