-- Schild TCB Stage 8.1D — NetServer (Ring 3) process body.
with System;
with Interfaces;
with Schild_E1000e;
with Schild_Net_Stack;
with Schild_Http_Server;
with Schild_Audit_Logger; use Schild_Audit_Logger;
with Schild_Config_Daemon; use Schild_Config_Daemon;

package body Schild_Net_Server with SPARK_Mode => Off is
   use Interfaces;

   -- Shared-frame copy helpers (linked from schild_net_runtime.c).
   procedure Shared_Copy_From (Dst : System.Address; Len : Unsigned_32);
   pragma Import (C, Shared_Copy_From, "schild_shared_copy_from");
   procedure Shared_Copy_To (Src : System.Address; Len : Unsigned_32);
   pragma Import (C, Shared_Copy_To, "schild_shared_copy_to");

   function Net_Init return Unsigned_32 is
   begin
      -- MMIO window at 0x600000 (mapped by Root Task via X86PageMap).
      Schild_E1000e.Init_MMIO (16#600000#);
      if not Schild_E1000e.Is_Ready then
         return 1;
      end if;
      -- H86/H91: NVMe belongs to the FS daemon, so this process has no local
      -- filesystem inside its VSpace.  Static HTTP requests must not reach the
      -- FS body (it would read the unmapped BAR0 at 0x620000) and answer 503
      -- (Local_FS is a compile-time False in the NetServer).
      Schild_Net_Stack.Init;
      return 0;
   end Net_Init;

   procedure C_Putln (Addr : System.Address; Len : Integer);
   pragma Import (C, C_Putln, "schild_uart_putln");
   procedure C_Log_Hex32 (V : Unsigned_32);
   pragma Import (C, C_Log_Hex32, "schild_log_hex32");

   --  RX diagnostic counter: dump the descriptor head/DD/RCTL roughly once a
   --  second while the polling loop runs, so we can see whether the device is
   --  actually writing frames into the ring.
   Poll_Count : Unsigned_32 := 0;

   function Net_Poll return Unsigned_32 is
   begin
      -- Clear the device-level interrupt (ICR read-to-clear) before dispatching,
      -- so the Root Task can safely ack the seL4 IRQ afterwards.
      Schild_E1000e.Clear_IRQ;
      --  Keepalive: gratuitous ARP every ~15 s (keeps the PHY out of LPI).
      Schild_Net_Stack.Keepalive_Tick;
      Poll_Count := Poll_Count + 1;
      if (Poll_Count and 16#00FF_FFFF#) = 0 then
         declare
            M : constant String := "[RX] RDH=";
         begin
            C_Putln (M'Address, M'Length);
            C_Log_Hex32 (Schild_E1000e.Read_RDH);
         end;
         declare
            M : constant String := " DD=";
         begin
            C_Putln (M'Address, M'Length);
            C_Log_Hex32 (Schild_E1000e.Rx_DD);
         end;
         declare
            M : constant String := " RCTL=";
         begin
            C_Putln (M'Address, M'Length);
            C_Log_Hex32 (Schild_E1000e.Read_RCTL);
         end;
         declare
            M : constant String := " STATUS=";
         begin
            C_Putln (M'Address, M'Length);
            C_Log_Hex32 (Schild_E1000e.Read_Status);
         end;
         declare
            M : constant String := " GPRC=";
         begin
            C_Putln (M'Address, M'Length);
            C_Log_Hex32 (Schild_E1000e.Read_GPRC);
         end;
         declare
            M : constant String := " RxIdx=";
         begin
            C_Putln (M'Address, M'Length);
            C_Log_Hex32 (Schild_E1000e.Read_Rx_Idx);
         end;
         declare
            M : constant String := " RDT=";
         begin
            C_Putln (M'Address, M'Length);
            C_Log_Hex32 (Schild_E1000e.Read_RDT);
         end;
         declare
            M : constant String := " S=";
         begin
            C_Putln (M'Address, M'Length);
            C_Log_Hex32 (Schild_E1000e.Read_Rx_Status);
         end;
         declare
            M : constant String := " RDBAL=";
         begin
            C_Putln (M'Address, M'Length);
            C_Log_Hex32 (Schild_E1000e.Read_RDBAL);
         end;
         declare
            M : constant String := " RingVA=";
         begin
            C_Putln (M'Address, M'Length);
            C_Log_Hex32 (Schild_E1000e.Read_Ring_VA);
         end;
         declare
            M : constant String := " RxAddr=";
         begin
            C_Putln (M'Address, M'Length);
            C_Log_Hex32 (Schild_E1000e.Read_Rx_Addr);
         end;
         declare
            M : constant String := " RxAtInit=";
         begin
            C_Putln (M'Address, M'Length);
            C_Log_Hex32 (Schild_E1000e.Read_Rx_Addr_At_Init);
         end;
         declare
            M : constant String := " MPC=";
         begin
            C_Putln (M'Address, M'Length);
            C_Log_Hex32 (Schild_E1000e.Read_MPC);
         end;
         declare
            M : constant String := " RNBC=";
         begin
            C_Putln (M'Address, M'Length);
            C_Log_Hex32 (Schild_E1000e.Read_RNBC);
         end;
         declare
            M : constant String := "" & ASCII.CR & ASCII.LF;
         begin
            C_Putln (M'Address, M'Length);
         end;
      end if;
      -- Full packet dispatch (EtherType -> ARP/IPv4/ICMP/TCP/HTTP) now runs
      -- inside NetServer; previously the received frame was discarded here.
      --  Drain the whole RX ring per interrupt: a burst (SYN -> ACK -> HTTP
      --  GET) must not be split across IRQs.  Process until the ring is empty
      --  or a cap is hit (bounds the work, prevents starvation).
      declare
         N : Unsigned_32 := 0;
      begin
         while Schild_Net_Stack.Poll_And_Process and then N < 64 loop
            N := N + 1;
         end loop;
         return (if N > 0 then 1 else 0);
      end;
   end Net_Poll;

   function Net_Link_Status return Unsigned_32 is
   begin
      -- Return the raw STATUS register: LU=bit1, GIO_MASTER_DISABLE=bit19,
      -- DMoff(PCIM_STATE)=bit30 — the Root Task decodes/prints it.
      return Schild_E1000e.Read_Status;
   end Net_Link_Status;

   function Net_Tx_Shared (Len : Unsigned_16) return Unsigned_32 is
      Buf : Schild_E1000e.Unsigned_8_Array (0 .. 2047);
   begin
      if Len = 0 or Len > 2048 then
         return 16#FFFF_FFFF#;
      end if;
      -- Read the frame the Root Task placed in the shared DMA frame.
      Shared_Copy_From (Buf'Address, Unsigned_32 (Len));
      Schild_E1000e.Send_Packet (Buf, Len);
      -- Echo the first byte: proves the shared frame round-tripped.
      return Unsigned_32 (Buf (0));
   end Net_Tx_Shared;

   function Net_Rx_Shared return Unsigned_32 is
      Buf : Schild_E1000e.Unsigned_8_Array (0 .. 2047);
      Len : Unsigned_16;
   begin
      if not Schild_E1000e.Poll_Rx (Buf, Len) then
         return 0;
      end if;
      -- Audit H22: Buf is 0..2047; Len must fit before Shared_Copy_To.
      if Len > 2048 then
         return 0;
      end if;
      -- Copy the received frame into the shared DMA frame for the Root Task.
      Shared_Copy_To (Buf'Address, Unsigned_32 (Len));
      return Unsigned_32 (Len);
   end Net_Rx_Shared;

   ----------------------------------------------------------------------------
   -- Stage 9: audit-log renderer exported to C (schild_audit_render).
   -- Reads the global audit-logger ring buffer via Buffered_Events/Read_Event
   -- and formats each Audit_Event as one text line. The public-profile logger
   -- is a stub (0 buffered events), so /debug honestly reports "0 buffered".
   ----------------------------------------------------------------------------
   Global_Logger : Audit_Logger;
   Global_Init   : Boolean := False;

   procedure Render_Audit_Log
     (Buffer     : System.Address;
      Max_Len    : Natural;
      Actual_Len : out Natural)
   is
      Buf : array (0 .. 4095) of Unsigned_8;
      for Buf'Address use Buffer;
      Pos : Integer := 0;
      Cap : constant Integer := (if Max_Len > 4096 then 4096 else Max_Len);
      LF  : constant String := (1 => ASCII.LF);

      procedure Put (S : String) is
      begin
         for I in S'Range loop
            exit when Pos >= Cap;
            Buf (Pos) := Character'Pos (S (I));
            Pos := Pos + 1;
         end loop;
      end Put;

      procedure Put_U64 (V : Unsigned_64) is
         Tmp : array (0 .. 19) of Unsigned_8;
         TP  : Integer := 19;
         Val : Unsigned_64 := V;
      begin
         if Val = 0 then
            Tmp (19) := 48;
            TP := 19;
         else
            while Val > 0 loop
               Tmp (TP) := 48 + Unsigned_8 (Val rem 10);
               TP := TP - 1;
               Val := Val / 10;
            end loop;
         end if;
         for J in TP + 1 .. 19 loop
            exit when Pos >= Cap;
            Buf (Pos) := Tmp (J);
            Pos := Pos + 1;
         end loop;
      end Put_U64;

      procedure Put_Severity (S : Audit_Level) is
      begin
         case S is
            when Emergency => Put ("EMERGENCY");
            when Alert     => Put ("ALERT");
            when Critical  => Put ("CRITICAL");
            when Error     => Put ("ERROR");
            when Warning   => Put ("WARNING");
            when Notice    => Put ("NOTICE");
            when Info      => Put ("INFO");
            when Debug     => Put ("DEBUG");
         end case;
      end Put_Severity;

      procedure Put_Domain (D : Config_Domain) is
      begin
         case D is
            when Domain_Security => Put ("SECURITY");
            when Domain_Network  => Put ("NETWORK");
            when Domain_Boot     => Put ("BOOT");
         end case;
      end Put_Domain;

      Ev : Audit_Event;
   begin
      Actual_Len := 0;
      if Cap <= 0 then
         return;
      end if;

      if not Global_Init then
         Initialize (Global_Logger, Warning);
         Global_Init := True;
      end if;

      Put ("Events buffered: ");
      Put_U64 (Unsigned_64 (Buffered_Events (Global_Logger)));
      Put (LF);

      while Buffered_Events (Global_Logger) > 0 loop
         Read_Event (Global_Logger, Ev);
         Put ("[ts=");
         Put_U64 (Ev.Timestamp);
         Put ("] ");
         Put_Severity (Ev.Severity);
         Put (" ");
         Put_Domain (Ev.Domain);
         Put (" ev=");
         Put_U64 (Ev.Event_ID);
         Put (" detail=");
         Put_U64 (Ev.Detail);
         Put (LF);
      end loop;

      Actual_Len := Natural (Pos);
   end Render_Audit_Log;

end Schild_Net_Server;
