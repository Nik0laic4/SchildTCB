-- Copyright (C) 2026 Aleksandr Irganov
-- SPDX-License-Identifier: GPL-2.0-only

-- AArch64 (Pi 4 / QEMU virt) console body: the PL011 driver.

with UART;

package body Schild_Console with SPARK_Mode => Off is

   procedure Init is
   begin
      null;  --  PL011 needs no init for the bare-metal smoke test
   end Init;

   procedure Put (C : Character) is
   begin
      UART.Put (C);
   end Put;

   procedure Put_Line (S : String) is
   begin
      UART.Put_Line (S);
   end Put_Line;

   procedure Flush is
   begin
      null;  --  UART.Put already blocks on the transmit-FIFO-full flag
   end Flush;

end Schild_Console;
