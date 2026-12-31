-- Schild TCB Stage 7.9: Network Stack Dispatcher
-- All Byte_Array types are subtypes of Schild_Net_Types.Byte_Array — compatible!

with System; with Interfaces; with Schild_Net_Types;
with Schild_Uart_Driver; with Schild_E1000e;
with Schild_Arp_Handler; with Schild_Ipv4_Handler;
with Schild_Tcp_Handler; with Schild_Udp_Handler; with Schild_Http_Server;
with Schild_Net_Core;   with Schild_Net_Glue;

package body Schild_Net_Stack with SPARK_Mode => Off is
   use Interfaces;
   subtype B is Schild_Net_Types.Byte_Array;
   subtype E is Schild_E1000e.Unsigned_8_Array;

   procedure C_Putln (Addr : System.Address; Len : Integer);
   pragma Import (C, C_Putln, "schild_uart_putln");

   -- IRQ-driven RX: the e1000e IRQ handler (vector 0x30) sets this flag on a
   -- RX interrupt; Run_Loop halts on it instead of busy-polling.  (Only the
   -- standalone kernel calls Run_Loop; the seL4 NetServer drives RX via its
   -- own seL4 IRQ notification + Poll_And_Process.)
   C_Rx_Pending : Unsigned_32;
   pragma Import (C, C_Rx_Pending, "e1000e_rx_pending");
   pragma Volatile (C_Rx_Pending);
   procedure C_Hlt;       pragma Import (C, C_Hlt,       "schild_hlt");
   procedure C_Sti;       pragma Import (C, C_Sti,       "schild_sti");
   procedure C_Cli;       pragma Import (C, C_Cli,       "schild_cli");
   -- Diagnostic: handler invocation count + TSC + hex logging.
   C_Irq_Count : Unsigned_32;
   pragma Import (C, C_Irq_Count, "e1000e_irq_count");
   pragma Volatile (C_Irq_Count);
   procedure C_Log_Hex32 (V : Unsigned_32);
   pragma Import (C, C_Log_Hex32, "schild_log_hex32");
   function C_Rdtsc return Unsigned_64;
   pragma Import (C, C_Rdtsc, "schild_rdtsc");

   Keepalive_Interval_Cycles : constant Unsigned_64 := 30_000_000_000;  -- ~15 s @ 2 GHz
   Last_Keepalive_Tsc : Unsigned_64 := 0;

   Arp_Table : Schild_Arp_Handler.Arp_Table :=
     [others => (IP => 0, MAC => [others => 0], Valid => False)];
   Tcp_Table : Schild_Tcp_Handler.Tcp_Conn_Table;

   --  Static TX/reply buffers (off the 16KB stack): Handle_Tcp's ~13KB of
   --  locals overflow the small NetServer stack (which lives inside .text),
   --  silently faulting the thread. Keep the big buffers at package scope.
   Tcp_Reply_Buf  : B (0 .. 1499);
   Tcp_Frame_Buf  : B (0 .. 1500);
   Tcp_Tx_Buf     : E (0 .. 1500);
   Http_Reply_Buf : B (0 .. 4095);
   Http_Tcp_Out   : B (0 .. 1500);
   Http_Frame_Buf : B (0 .. 1500);
   Http_Tx_Buf    : E (0 .. 1500);

   Msg_Rx_Arp : constant String := "[NET] RX ARP";
   Msg_Rx_Ipv : constant String := "[NET] RX IPv4";
   Msg_Rx_Irq : constant String := "[IRQ] e1000e RX";

   procedure Flush_Log_To_Nvme is
   begin
      --  H86: the NVMe moved to the FS daemon. The audit log is persisted via IPC
      --  (Persist_Audit_Log -> FS op=5 Append), so the net stack must not write
      --  the FS daemon's NVMe directly. No-op keeps the netserver.elf link clean.
      null;
   end Flush_Log_To_Nvme;

   procedure B_to_E (Src : B; Dst : out E; Len : Integer) is
   begin for J in 0 .. Len - 1 loop Dst (J) := Src (Src'First + J); end loop; end B_to_E;

   procedure Handle_Arp  (Rx_Buf : E; Rx_Len : Unsigned_16);
   procedure Handle_Ipv4 (Rx_Buf : E; Rx_Len : Unsigned_16);
   procedure Handle_Icmp (Rx_Buf : E; Ipv4_Res : Schild_Ipv4_Handler.Ipv4_Result; Ipv4_Raw : B);
   procedure Handle_Tcp  (Rx_Buf : E; Ipv4_Res : Schild_Ipv4_Handler.Ipv4_Result; Ipv4_Raw : B);
   procedure Handle_Udp  (Rx_Buf : E; Ipv4_Res : Schild_Ipv4_Handler.Ipv4_Result; Ipv4_Raw : B);

   procedure Init is
      Msg : constant String := "[NET] Stack ready. Listening on :80";
   begin
      -- NVMe is already initialized by the kernel entry; re-initializing here
      -- would re-reset the SM981 controller and hang on real hardware.
      -- Connection table defaults to CLOSED; inbound SYNs allocate a slot on demand.
      C_Putln (Msg'Address, Msg'Length);
      Flush_Log_To_Nvme;
   end Init;

   function Poll_And_Process return Boolean is
      Rx_Buf  : E (0 .. 2047);
      Rx_Len  : Unsigned_16;
   begin
      if not Schild_E1000e.Poll_Rx (Rx_Buf, Rx_Len) then
         return False;
      end if;
      if Rx_Len >= 14 then
         declare
            Eth_Type : constant Unsigned_16 :=
              Shift_Left (Unsigned_16 (Rx_Buf (12)), 8) or Unsigned_16 (Rx_Buf (13));
         begin
            if Eth_Type = Schild_Net_Types.Ether_Type_ARP then
               C_Putln (Msg_Rx_Arp'Address, Msg_Rx_Arp'Length);
               Handle_Arp (Rx_Buf, Rx_Len);
            elsif Eth_Type = Schild_Net_Types.Ether_Type_IPv4 then
               C_Putln (Msg_Rx_Ipv'Address, Msg_Rx_Ipv'Length);
               Handle_Ipv4 (Rx_Buf, Rx_Len);
            end if;
         end;
      end if;
      return True;
   end Poll_And_Process;

   procedure Run_Loop is
      Pkt_Count : Unsigned_32 := 0;
      Msg_Cnt   : constant String := "[IRQ] irq_count=0x";
   begin
      loop
         -- IRQ-driven idle: halt until the RX interrupt fires. The cli/sti
         -- dance around the flag check closes the missed-wakeup race: while
         -- interrupts are disabled the flag check is safe, and sti+hlt is
         -- atomic on x86, so a flag set by the handler between the check and
         -- hlt still wakes the CPU on the pending interrupt.
         C_Cli;
         while C_Rx_Pending = 0 loop
            C_Sti;
            C_Hlt;
            C_Cli;
         end loop;
         C_Sti;
         C_Rx_Pending := 0;
         C_Putln (Msg_Rx_Irq'Address, Msg_Rx_Irq'Length);
         C_Putln (Msg_Cnt'Address, Msg_Cnt'Length);
         C_Log_Hex32 (C_Irq_Count);
         -- Drain the RX ring: one interrupt can signal up to NUM_DESC frames.
         for K in 1 .. 8 loop
            exit when not Poll_And_Process;
            Pkt_Count := Pkt_Count + 1;
            if (Pkt_Count and 7) = 0 then
               Flush_Log_To_Nvme;  -- NVMe write ~ms: flush every 8 packets
            end if;
         end loop;
      end loop;
   end Run_Loop;

   procedure Handle_Arp (Rx_Buf : E; Rx_Len : Unsigned_16) is
      --  Option A: the proved crate parser reads the FULL Ethernet+ARP frame at
      --  absolute offsets; the substantive checks move here (the thin glue).
      Crate_Buf : Schild_Net_Core.Byte_Array;
      Arp_Frame : Schild_Net_Core.Arp_Frame;
      Opcode    : Unsigned_16;
      Target_IP : Unsigned_32;
      Arp_Pkt   : Schild_Arp_Handler.Arp_Packet;
      Reply_Buf : B (0 .. 41);
      Reply_Len : Unsigned_16;
      Tx_Buf    : E (0 .. 41);
   begin
      --  Type adapter: the crate's Byte_Array is a fixed 0..2047 named type;
      --  the x86 RX buffer is Schild_E1000e.Unsigned_8_Array.  Copy once.
      for J in 0 .. 2047 loop
         Crate_Buf (J) := Rx_Buf (J);
      end loop;
      Arp_Frame := Schild_Net_Core.Parse_Arp (Crate_Buf, Natural (Rx_Len));
      Opcode    := Schild_Net_Glue.To_U16 (Arp_Frame.Opcode);
      Target_IP := Schild_Net_Glue.To_U32 (Arp_Frame.Target_Ip);
      if Opcode = Schild_Arp_Handler.ARP_Request
        and then Target_IP = Schild_Arp_Handler.Our_IP then
         --  Reconstruct the combined request record for the unchanged TX builder.
         Arp_Pkt := (HW_Type => 0, Proto_Type => 0, HW_Len => 6, Proto_Len => 4,
                     Operation => 0, Sender_MAC => [others => 0],
                     Sender_IP => 0, Target_MAC => [others => 0], Target_IP => 0);
         for J in 0 .. 5 loop
            Arp_Pkt.Sender_MAC (J) := Arp_Frame.Sender_Mac (J);
         end loop;
         Arp_Pkt.Sender_IP := Schild_Net_Glue.To_U32 (Arp_Frame.Sender_Ip);
         declare
            Drv_MAC : constant Schild_E1000e.Mac_Addr := Schild_E1000e.Get_MAC;
            Our_MAC : Schild_Arp_Handler.Mac_Addr;
         begin
            for J in 0 .. 5 loop Our_MAC (J) := Drv_MAC (J); end loop;
            Schild_Arp_Handler.Build_Arp_Reply (Arp_Pkt, Our_MAC, Reply_Buf, Reply_Len);
         end;
         B_to_E (Reply_Buf, Tx_Buf, Integer (Reply_Len));
         declare
            M : constant String := "[NET] TX ARP" & ASCII.CR & ASCII.LF;
         begin
            C_Putln (M'Address, M'Length);
         end;
         Schild_E1000e.Send_Packet (Tx_Buf, Reply_Len);
      end if;
   end Handle_Arp;

   procedure Handle_Ipv4 (Rx_Buf : E; Rx_Len : Unsigned_16) is
      Plen : constant Integer := Integer (Rx_Len) - 14;
      Ipv4_Raw : B (0 .. Plen - 1);
      Crate_Buf : Schild_Net_Core.Byte_Array;
      Ipv4_Hdr  : Schild_Net_Core.IPv4_Header;
      Ipv4_Res : Schild_Ipv4_Handler.Ipv4_Result;
      Ipv4_OK  : Boolean;
   begin
      for J in Ipv4_Raw'Range loop Ipv4_Raw (J) := Rx_Buf (14 + J); end loop;
      for J in 0 .. 2047 loop Crate_Buf (J) := Rx_Buf (J); end loop;
      Ipv4_Hdr := Schild_Net_Core.Parse_Ipv4 (Crate_Buf, Natural (Rx_Len));
      Schild_Ipv4_Handler.Parse_Ipv4 (Ipv4_Raw, Ipv4_Res, Ipv4_OK);
      --  Option A: the proved crate parses Proto/Dst, the proved glue checks the
      --  checksum and Is_For_Us; the x86 Parse_Ipv4 result is kept only for the
      --  payload geometry (Payload_Off/Len) that the ICMP/TCP handlers consume.
      --  Ipv4_Header_Valid is the proved validity predicate (checksum folded
      --  sum == 0); callers must not compare the raw Ipv4_Checksum to anything.
      if not Ipv4_OK
        or not Schild_Net_Glue.Ipv4_Is_For_Us (Ipv4_Hdr.Dst, Schild_Ipv4_Handler.Our_IP)
        or not Schild_Net_Glue.Ipv4_Header_Valid (Crate_Buf)
      then
         return;
      end if;
      if Ipv4_Hdr.Proto = Schild_Ipv4_Handler.Proto_ICMP then
         Handle_Icmp (Rx_Buf, Ipv4_Res, Ipv4_Raw);
      elsif Ipv4_Hdr.Proto = Schild_Ipv4_Handler.Proto_TCP then
         declare
            M : constant String := "[NET] RX TCP" & ASCII.CR & ASCII.LF;
         begin
            C_Putln (M'Address, M'Length);
         end;
         Handle_Tcp (Rx_Buf, Ipv4_Res, Ipv4_Raw);
      elsif Ipv4_Hdr.Proto = Schild_Ipv4_Handler.Proto_UDP then
         declare
            M : constant String := "[NET] RX UDP" & ASCII.CR & ASCII.LF;
         begin
            C_Putln (M'Address, M'Length);
         end;
         Handle_Udp (Rx_Buf, Ipv4_Res, Ipv4_Raw);
      end if;
   end Handle_Ipv4;

   procedure Handle_Icmp (Rx_Buf : E; Ipv4_Res : Schild_Ipv4_Handler.Ipv4_Result;
                          Ipv4_Raw : B) is
      POff : constant Integer := Integer (Ipv4_Res.Payload_Off);
      PLen : constant Integer := Integer (Ipv4_Res.Payload_Len);
   begin
      if Ipv4_Raw (POff) /= 8 then return; end if;
      declare
         Icmp_Reply : B (0 .. PLen + 33);
         Icmp_Len   : Unsigned_16;
         Dst_MAC, Src_MAC : Schild_Ipv4_Handler.Unsigned_8_Array_6;
         Tx_Buf : E (0 .. PLen + 33);
      begin
         -- Reply: Dst = sender's MAC (Rx_Buf 6..11), Src = our MAC (Rx_Buf 0..5).
         for J in 0 .. 5 loop Dst_MAC (J) := Rx_Buf (6 + J); Src_MAC (J) := Rx_Buf (J); end loop;
         for J in 0 .. PLen - 1 loop Icmp_Reply (34 + J) := Ipv4_Raw (POff + J); end loop;
         Icmp_Reply (34) := 0; Icmp_Reply (36) := 0; Icmp_Reply (37) := 0;
         Schild_Ipv4_Handler.Build_Ipv4_Frame (Dst_MAC, Src_MAC,
           Schild_Ipv4_Handler.Proto_ICMP, Ipv4_Res.Header.Src_IP,
           Icmp_Reply (34 .. 34 + PLen - 1), Icmp_Reply, Icmp_Len);
         B_to_E (Icmp_Reply, Tx_Buf, Integer (Icmp_Len));
         declare
            M : constant String := "[NET] TX ICMP" & ASCII.CR & ASCII.LF;
         begin
            C_Putln (M'Address, M'Length);
         end;
         Schild_E1000e.Send_Packet (Tx_Buf, Icmp_Len);
      end;
   end Handle_Icmp;

   procedure Handle_Udp (Rx_Buf : E; Ipv4_Res : Schild_Ipv4_Handler.Ipv4_Result;
                         Ipv4_Raw : B) is
      POff : constant Integer := Integer (Ipv4_Res.Payload_Off);
      PLen : constant Integer := Integer (Ipv4_Res.Payload_Len);
   begin
      --  A UDP header is 8 bytes; drop shorter payloads so the parse stays
      --  inside the received frame (Process_Udp_Datagram Pre: length >= 8).
      if PLen < 8 then
         declare
            M : constant String := "[UDP] parse FAIL len=" & ASCII.CR & ASCII.LF;
         begin
            C_Putln (M'Address, M'Length);
            C_Log_Hex32 (Unsigned_32 (PLen));
         end;
         return;
      end if;
      declare
         Udp_Raw  : B (0 .. PLen - 1);
         Passport : Schild_Udp_Handler.Udp_Header_Passport;
         Udp_OK   : Boolean;
      begin
         for J in Udp_Raw'Range loop Udp_Raw (J) := Ipv4_Raw (POff + J); end loop;
         Schild_Udp_Handler.Process_Udp_Datagram (Udp_Raw, Passport, Udp_OK);
         if Udp_OK then
            declare
               M : constant String := "[UDP] ok" & ASCII.CR & ASCII.LF;
            begin
               C_Putln (M'Address, M'Length);
            end;
         else
            declare
               M : constant String := "[UDP] len FAIL" & ASCII.CR & ASCII.LF;
            begin
               C_Putln (M'Address, M'Length);
            end;
         end if;
      end;
   end Handle_Udp;

   procedure Handle_Tcp (Rx_Buf : E; Ipv4_Res : Schild_Ipv4_Handler.Ipv4_Result;
                         Ipv4_Raw : B) is
      POff : constant Integer := Integer (Ipv4_Res.Payload_Off);
      PLen : constant Integer := Integer (Ipv4_Res.Payload_Len);
      Dst_MAC, Src_MAC : Schild_Ipv4_Handler.Unsigned_8_Array_6;
      Crate_Buf : Schild_Net_Core.Byte_Array;
      Tcp_Seg   : Schild_Net_Core.Tcp_Segment;
      Tcp_Raw : B (0 .. PLen - 1);
      Tcp_Hdr : Schild_Tcp_Handler.Tcp_Header;
      Tcp_OK  : Boolean;
      Reply_Len : Unsigned_16;
      Has_Data  : Boolean;
      Frame_Len : Unsigned_16;
      Data_Off  : Integer;
      Conn_Idx  : Integer;
   begin
      declare
         M : constant String := "[TCP] enter";
      begin
         C_Putln (M'Address, M'Length);
      end;
      for J in Tcp_Raw'Range loop Tcp_Raw (J) := Ipv4_Raw (POff + J); end loop;
      -- Option A: copy the full frame once for the proved crate parser (which
      -- reads Ethernet + IPv4 + TCP at absolute offsets) and the proved
      -- checksum predicate.
      for J in 0 .. 2047 loop Crate_Buf (J) := Rx_Buf (J); end loop;
      -- Reply: Dst = sender's MAC (Rx_Buf 6..11), Src = our MAC (Rx_Buf 0..5).
      for J in 0 .. 5 loop Dst_MAC (J) := Rx_Buf (6 + J); Src_MAC (J) := Rx_Buf (J); end loop;
      -- A TCP header is at least 20 bytes; drop short segments before the
      -- byte-level parse so the crate parser and the checksum stay inside the
      -- received frame (the crate's Parse_Tcp reads through the Flags byte).
      if Tcp_Raw'Length < 20 then
         declare
            M : constant String := "[TCP] parse FAIL len=";
         begin
            C_Putln (M'Address, M'Length);
            C_Log_Hex32 (Unsigned_32 (Tcp_Raw'Length));
         end;
         return;
      end if;
      Tcp_Seg := Schild_Net_Core.Parse_Tcp (Crate_Buf, Natural (14 + POff + PLen));
      Tcp_OK  := Tcp_Seg.Valid;
      if not Tcp_OK then
         declare
            M : constant String := "[TCP] parse FAIL len=";
         begin
            C_Putln (M'Address, M'Length);
            C_Log_Hex32 (Unsigned_32 (Tcp_Raw'Length));
         end;
         return;
      end if;
      -- Populate the FSM's Tcp_Header from the proved byte-level parse: the
      -- ports / seq / ack / data-offset / flags are proved; Window, Checksum
      -- and Urgent_Ptr are not consumed by the FSM and are left zero.
      Tcp_Hdr := (Src_Port => Schild_Net_Glue.To_U16 (Tcp_Seg.Src_Port),
                  Dst_Port => Schild_Net_Glue.To_U16 (Tcp_Seg.Dst_Port),
                  Seq_Num  => Schild_Net_Glue.To_U32 (Tcp_Seg.Seq),
                  Ack_Num  => Schild_Net_Glue.To_U32 (Tcp_Seg.Ack),
                  Data_Off => Tcp_Seg.Data_Off,
                  Flags    => Tcp_Seg.Flags,
                  Window   => 0, Checksum => 0, Urgent_Ptr => 0);
      Data_Off := (Integer (Tcp_Hdr.Data_Off) / 16) * 4;
      if Data_Off < 20 then Data_Off := 20; end if;
      --  Upper-bound guard: reject segments whose header offset exceeds the
      --  received payload, so the payload slice can never run off the buffer.
      if Data_Off > Tcp_Raw'Length then
         declare
            M : constant String := "[TCP] bad data-off=";
         begin
            C_Putln (M'Address, M'Length);
            C_Log_Hex32 (Unsigned_32 (Data_Off));
         end;
         return;
      end if;
      -- Proved TCP checksum predicate (pseudo-header + segment, folded sum
      -- == 0), replacing the local handler's Validate_Tcp_Checksum.
      if not Schild_Net_Glue.Tcp_Header_Valid (Crate_Buf, Natural (14 + POff + PLen)) then
         declare
            M : constant String := "[TCP] checksum FAIL";
         begin
            C_Putln (M'Address, M'Length);
         end;
         return;
      end if;
      -- Demultiplex by (source IP, source port); allocate a fresh slot for a
      -- new SYN so multiple concurrent clients are served independently.
      Schild_Tcp_Handler.Find_Connection
        (Tcp_Table, Ipv4_Res.Header.Src_IP, Tcp_Hdr.Src_Port, Conn_Idx);
      if Conn_Idx < 0 and then (Tcp_Hdr.Flags and Schild_Tcp_Handler.Flag_SYN) /= 0 then
         Schild_Tcp_Handler.Alloc_Connection (Tcp_Table, Conn_Idx);
      end if;
      if Conn_Idx < 0 then
         declare
            M : constant String := "[TCP] no connection";
         begin
            C_Putln (M'Address, M'Length);
         end;
         return;
      end if;
      declare
         M : constant String := "[TCP] proc port=";
      begin
         C_Putln (M'Address, M'Length);
         C_Log_Hex32 (Unsigned_32 (Tcp_Hdr.Dst_Port));
      end;
      Schild_Tcp_Handler.Process_Tcp (Tcp_Table (Conn_Idx), Tcp_Hdr, Ipv4_Res.Header.Src_IP,
        Dst_MAC, Tcp_Raw (Data_Off .. Tcp_Raw'Last),
        Tcp_Reply_Buf, Reply_Len, Has_Data);
      if Reply_Len = 0 and then not Has_Data then
         declare
            M : constant String := "[TCP] no-reply flags=";
         begin
            C_Putln (M'Address, M'Length);
            C_Log_Hex32 (Unsigned_32 (Tcp_Hdr.Flags));
         end;
      end if;
      if Reply_Len > 0 then
         Schild_Ipv4_Handler.Build_Ipv4_Frame (Dst_MAC, Src_MAC,
           Schild_Ipv4_Handler.Proto_TCP, Ipv4_Res.Header.Src_IP,
           Tcp_Reply_Buf (0 .. Integer (Reply_Len) - 1), Tcp_Frame_Buf, Frame_Len);
         B_to_E (Tcp_Frame_Buf, Tcp_Tx_Buf, Integer (Frame_Len));
         declare
            M : constant String := "[NET] TX TCP" & ASCII.CR & ASCII.LF;
         begin
            C_Putln (M'Address, M'Length);
         end;
         Schild_E1000e.Send_Packet (Tcp_Tx_Buf, Frame_Len);
      end if;
      if Has_Data then
         declare
            Http_Payload : B (0 .. Tcp_Raw'Last - Data_Off);
            Http_Len, Tcp_DLen : Unsigned_16;
            Http_OK : Boolean;
            Http_FLen : Unsigned_16;
         begin
            for J in Http_Payload'Range loop
               Http_Payload (J) := Tcp_Raw (Data_Off + J); end loop;
            Schild_Http_Server.Handle_Request (Http_Payload, Http_Reply_Buf, Http_Len, Http_OK);
            declare
               M : constant String := "[HTTP] req handled";
            begin
               C_Putln (M'Address, M'Length);
            end;
            if Http_OK then
               -- Audit H33/H36: Build_Tcp_Reply Pre (Reply_Buf'Length >=
               -- Payload'Length + 20) and Build_Ipv4_Frame Pre (Frame_Buf'Length
               -- >= Payload'Length + 34) are not enforced at this Off caller.
               -- Tcp_Out = 1501 bytes, Http_Frame = 1501 bytes. Safe bound:
               --   20 + Http_Len <= 1501           -> Http_Len <= 1481
               --   34 + (20 + Http_Len) <= 1501    -> Http_Len <= 1447
               -- Minimum is 1447. Reject oversize responses to prevent OOB.
               if Integer (Http_Len) > 1447 then
                  declare
                     M : constant String := "[HTTP] oversize response rejected";
                  begin
                     C_Putln (M'Address, M'Length);
                  end;
                  -- Do not transmit; connection will time out on the peer side.
                  -- A proper 413 response is a future task (audit H40).
               else
               Schild_Tcp_Handler.Build_Tcp_Reply (Tcp_Table (Conn_Idx),
                 Schild_Tcp_Handler.Flag_PSH or Schild_Tcp_Handler.Flag_ACK,
                 Tcp_Table (Conn_Idx).Our_Seq, Tcp_Table (Conn_Idx).Client_Seq,
                  Http_Reply_Buf (0 .. Integer (Http_Len) - 1), Http_Tcp_Out, Tcp_DLen);
               Schild_Ipv4_Handler.Build_Ipv4_Frame (Dst_MAC, Src_MAC,
                 Schild_Ipv4_Handler.Proto_TCP, Ipv4_Res.Header.Src_IP,
                 Http_Tcp_Out (0 .. Integer (Tcp_DLen) - 1), Http_Frame_Buf, Http_FLen);
               B_to_E (Http_Frame_Buf, Http_Tx_Buf, Integer (Http_FLen));
               Schild_E1000e.Send_Packet (Http_Tx_Buf, Http_FLen);
               declare
                  M : constant String := "[HTTP] reply sent";
               begin
                  C_Putln (M'Address, M'Length);
               end;
               -- Advance our sequence past the response body we just sent so
               -- the next response carries a fresh Seq_Num.
               Tcp_Table (Conn_Idx).Our_Seq := Tcp_Table (Conn_Idx).Our_Seq + Unsigned_32 (Http_Len);

               --  HTTP/1.0 always answers "Connection: close": send FIN so the
               --  peer (a mobile browser) sees the connection closed and
               --  renders instead of spinning forever.
               Schild_Tcp_Handler.Initiate_Close (Tcp_Table (Conn_Idx), Http_Tcp_Out, Tcp_DLen);
               if Tcp_DLen > 0 then
                  Schild_Ipv4_Handler.Build_Ipv4_Frame (Dst_MAC, Src_MAC,
                    Schild_Ipv4_Handler.Proto_TCP, Ipv4_Res.Header.Src_IP,
                    Http_Tcp_Out (0 .. Integer (Tcp_DLen) - 1), Http_Frame_Buf, Http_FLen);
                  B_to_E (Http_Frame_Buf, Http_Tx_Buf, Integer (Http_FLen));
                  Schild_E1000e.Send_Packet (Http_Tx_Buf, Http_FLen);
                  declare
                     M : constant String := "[TCP] FIN sent";
                  begin
                     C_Putln (M'Address, M'Length);
                  end;
               end if;
               end if;  -- Audit H33/H36: close oversize guard
            else
               declare
                  M : constant String := "[HTTP] req FAILED";
               begin
                  C_Putln (M'Address, M'Length);
               end;
            end if;
         end;
      end if;
   end Handle_Tcp;

   --  Gratuitous ARP (broadcast ARP request for our own IP) + padding to the
   --  60-byte minimum Ethernet frame.  Used as a keepalive: transmits a small
   --  broadcast so the PHY never goes idle long enough to enter LPI.
   procedure Send_Keepalive is
      Frame  : E (0 .. 59) := [others => 0];
      Drv_MAC : constant Schild_E1000e.Mac_Addr := Schild_E1000e.Get_MAC;
      Our_MAC : Schild_Arp_Handler.Mac_Addr;
      IP      : constant Unsigned_32 := Schild_Arp_Handler.Our_IP;
   begin
      for J in 0 .. 5 loop Our_MAC (J) := Drv_MAC (J); end loop;
      --  Ethernet: Dst = FF×6, Src = our MAC, EtherType = ARP (0x0806).
      for J in 0 .. 5 loop Frame (J) := 16#FF#; end loop;
      for J in 0 .. 5 loop Frame (6 + J) := Our_MAC (J); end loop;
      Frame (12) := 16#08#; Frame (13) := 16#06#;
      --  ARP: HW=1, Proto=0x0800, HWlen=6, Plen=4, Op=1 (request).
      Frame (14) := 16#00#; Frame (15) := 16#01#;
      Frame (16) := 16#08#; Frame (17) := 16#00#;
      Frame (18) := 16#06#; Frame (19) := 16#04#;
      Frame (20) := 16#00#; Frame (21) := 16#01#;
      --  Sender MAC = our MAC, Sender IP = our IP.
      for J in 0 .. 5 loop Frame (22 + J) := Our_MAC (J); end loop;
      Frame (28) := Unsigned_8 (Shift_Right (IP, 24) and 16#FF#);
      Frame (29) := Unsigned_8 (Shift_Right (IP, 16) and 16#FF#);
      Frame (30) := Unsigned_8 (Shift_Right (IP, 8) and 16#FF#);
      Frame (31) := Unsigned_8 (IP and 16#FF#);
      --  Target MAC = 0 (bytes 32..37 stay 0), Target IP = our IP.
      Frame (38) := Unsigned_8 (Shift_Right (IP, 24) and 16#FF#);
      Frame (39) := Unsigned_8 (Shift_Right (IP, 16) and 16#FF#);
      Frame (40) := Unsigned_8 (Shift_Right (IP, 8) and 16#FF#);
      Frame (41) := Unsigned_8 (IP and 16#FF#);
      Schild_E1000e.Send_Packet (Frame, 60);
   end Send_Keepalive;

   procedure Keepalive_Tick is
      Now : constant Unsigned_64 := C_Rdtsc;
   begin
      if Last_Keepalive_Tsc = 0
        or else Now - Last_Keepalive_Tsc >= Keepalive_Interval_Cycles
      then
         Send_Keepalive;
         Last_Keepalive_Tsc := Now;
      end if;
   end Keepalive_Tick;

end Schild_Net_Stack;
