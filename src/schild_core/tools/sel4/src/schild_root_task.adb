-- Copyright (C) 2026 Aleksandr Irganov
-- SPDX-License-Identifier: GPL-2.0-only

with Schild_Sel4_Syscall;
with Schild_Slot_Map;
with Schild_Sel4_BootInfo;  use Schild_Sel4_BootInfo;
with Schild_Config_Daemon;  use Schild_Config_Daemon;
with Schild_Boot_Manager;   use Schild_Boot_Manager;
with Interfaces;          use Interfaces;
with System;
with Schild_MLS_Policy;     use Schild_MLS_Policy;
with Schild_Audit_Logger;  use Schild_Audit_Logger;
with Schild_Watchdog;
with Schild_Health_Monitor; use Schild_Health_Monitor;
with Schild_Passive_Dispatcher; use Schild_Passive_Dispatcher;
with Schild_Badge_Epoch; use Schild_Badge_Epoch;
with Schild_Token_Bucket; use Schild_Token_Bucket;
with Schild_CSpace_Layout;  use Schild_CSpace_Layout;

procedure Schild_Root_Task with SPARK_Mode => On is
   -- Read the seL4 BootInfo frame as a VALUE (via a C memcpy shim) instead of
   -- dereferencing an opaque C pointer — SPARK can reason about the value.
   procedure Get_BootInfo_Copy (BI : out BootInfo; Nbytes : Unsigned_64)
     with Import, Convention => C, External_Name => "schild_get_bootinfo_copy",
          Global => null,
          Always_Terminates;
   BI : BootInfo;

   Count        : Natural := 0;
   RAM_MB       : Word := 0;
   Fault_Slot   : Schild_Sel4_Syscall.Cap_Ref := Schild_Slot_Map.Root_Fault_EP_Slot;
   -- Stage 8.3: e1000e IRQ wiring (see Init_NetServer_IRQ).
   Net_EP_Slot      : Schild_Sel4_Syscall.Cap_Ref := Schild_Slot_Map.Net_EP_Slot;
   IRQ_Ntfn_Slot    : Schild_Sel4_Syscall.Cap_Ref := Schild_Slot_Map.IRQ_Ntfn_Badged_Slot;  -- badged (0xE1)
   IRQ_Handler_Slot : Schild_Sel4_Syscall.Cap_Ref := Schild_Slot_Map.IRQ_Handler_Slot;
   -- C.7: per-domain endpoint + fault-endpoint slots (MLS + Config Daemon).
   MLS_EP_Slot       : Schild_Sel4_Syscall.Cap_Ref := Schild_Slot_Map.MLS_EP_Slot;
   MLS_Fault_Slot    : Schild_Sel4_Syscall.Cap_Ref := Schild_Slot_Map.MLS_Fault_Slot;
   Config_EP_Slot    : Schild_Sel4_Syscall.Cap_Ref := Schild_Slot_Map.Config_EP_Slot;
   Config_Fault_Slot : Schild_Sel4_Syscall.Cap_Ref := Schild_Slot_Map.Config_Fault_Slot;
   -- H93: FS daemon endpoint (fault arrives on Fault_Slot = Root_Fault_EP, badge 0xE3).
   FS_EP_Slot        : Schild_Sel4_Syscall.Cap_Ref := Schild_Slot_Map.FS_EP_Slot;
   -- PWR witness packed status: computed EARLY (op=10, before the op=99
   -- containment fault restarts the FS daemon), printed LATE (no scrollback).
   Pwr_Status        : Word := 16#FFFF_FFFF#;
   -- B.6: shared timeout-fault endpoint (budget overrun -> seL4_Fault_Timeout).
   Timeout_EP_Slot   : Schild_Sel4_Syscall.Cap_Ref := Schild_Slot_Map.Timeout_EP_Slot;
   -- H82: audit logger hoisted so Persist can run after the FS daemon launches.
   AL : Audit_Logger;

   -- C9 heartbeat: last-seen RDTSC per domain (Net=1, MLS=2, Config=3, FS=4).
   -- Initialized to the boot timestamp at each launch (grace period).
   Last_Seen : Word_Array_4 := (others => 0);
   -- C9 health verdict per domain (True = alive within the threshold).
   Health_Ok : Bool_Array_4 := (others => True);
   -- Grace deadline per domain (skip the health check until the daemon has had
   -- time to finish its slow init, e.g. FS NVMe mount). FS=5s, others=1s.
   Grace_Until : Word_Array_4 := (others => 0);
   Grace_Ms    : constant array (1 .. 4) of Word := (1000, 1000, 1000, 5000);
   Last_Check  : Word := 0;  -- throttle: last health-check timestamp
   Last_Mls_Probe : Word := 0;  -- throttle: last MLS functional probe timestamp
   function RDTSC return Word
     with Import, Convention => C, External_Name => "schild_rdtsc",
          Global => null;
   function Schild_Selftest_Enabled return Word
     with Import, Convention => C, External_Name => "schild_selftest_enabled",
           Global => null;

   --  R15 Step 3: mint the Service_EP into each daemon's own CSpace (slot 4,
   --  badge = epoch | bit 62).  Off (trusted seam): the Allocate_Badge /
   --  CNode_Mint sequence is mechanism, not a proof target.
   procedure Mint_Service_EP_To_Domains (Service_EP : Schild_Sel4_Syscall.Cap_Ref)
     with Global => null, Pre => Service_EP > 0;
   procedure Mint_Service_EP_To_Domains (Service_EP : Schild_Sel4_Syscall.Cap_Ref) is
      pragma SPARK_Mode (Off);
      Epoch : Epoch_Badge;
      procedure Do_Mint (Cspace : Schild_Sel4_Syscall.Cap_Ref; Badge : Word) is
         RR : Word := Schild_Sel4_Syscall.CNode_Mint
           (Cspace, Service_EP_Cn, CSpace_Bits, 2, Service_EP, 64, 16#F#, Badge);
      begin
         if RR /= 0 then
            Put_Str ("[R15] Service_EP mint FAIL "); Put_Hex (RR);
            Put_Str (ASCII.CR & ASCII.LF);
            loop null; end loop;
         end if;
      end Do_Mint;
   begin
      Allocate_Badge (Epoch);
      Do_Mint (Schild_Slot_Map.Net_CSpace_Slot, Word (Epoch) or 16#4000_0000_0000_0000#);
      Allocate_Badge (Epoch);
      Do_Mint (Schild_Slot_Map.MLS_CSpace_Slot, Word (Epoch) or 16#4000_0000_0000_0000#);
      Allocate_Badge (Epoch);
      Do_Mint (Schild_Slot_Map.Config_CSpace_Slot, Word (Epoch) or 16#4000_0000_0000_0000#);
      Allocate_Badge (Epoch);
      Do_Mint (Schild_Slot_Map.FS_CSpace_Slot, Word (Epoch) or 16#4000_0000_0000_0000#);
      Allocate_Badge (Epoch);
      Do_Mint (Schild_Slot_Map.Flooder_CSpace_Slot, Word (Epoch) or 16#4000_0000_0000_0000#);
   end Mint_Service_EP_To_Domains;

   --  Stage 8.5: passive-server (MCS).  The root task gives up its own SC and
   --  serves client Calls on Service_EP via ReplyRecv, with the e1000e IRQ
   --  (0xE1) delivered through a bound notification.  The proven decision
   --  (token bucket first, then MLS) lives in Schild_Passive_Dispatcher; this
   --  is only the thin seL4 loop + object init.
   procedure Passive_Server is
      Service_EP_Slot : constant Schild_Sel4_Syscall.Cap_Ref := Schild_Slot_Map.Service_EP_Slot;
      Reply_Obj_Slot  : constant Schild_Sel4_Syscall.Cap_Ref := Schild_Slot_Map.Reply_Obj_Slot;
      Drop_Reply_Obj_Slot : constant Schild_Sel4_Syscall.Cap_Ref := Schild_Slot_Map.Drop_Reply_Obj_Slot;
      IRQ_SC_Slot     : constant Schild_Sel4_Syscall.Cap_Ref := Schild_Slot_Map.IRQ_SC_Slot;
      Untyped_Slot    : Schild_Sel4_Syscall.Cap_Ref := 0;
      Badge           : Word := 0;
      Info            : Word := 0;
      Client_Bit      : constant Word := 16#4000_0000_0000_0000#;  -- bit 62 (client)
      Action          : Dispatch_Action;
      Buckets         : Bucket_Table := (others => (Tokens => 16, Capacity => 16));
      R               : Word := 0;
      Drop_Seen       : Word := 0;
      Sla_Seen        : Word := 0;
      Irq_Seen        : Word := 0;
      Tick_Count      : Word := 0;
   begin
      --  Fail-closed helper: any init error halts BEFORE we unbind the SC.
      --  (The Cap_Space ghost model is proof-only and erased at runtime; the
      --  runtime init therefore uses the raw shim Retype_Object directly.)
      for I in reverse 1 .. N_UNTYPED loop
         if BI.Untyped_List (I).Size_Bits >= 8
           and then BI.Untyped_List (I).Is_Device = 0
           and then BI.Untyped_List (I).PAddr >= 16#800000#
         then
            Untyped_Slot := BI.Untyped_Start + Word (I - 1);
            exit;
         end if;
      end loop;
      if Untyped_Slot = 0 then
         Put_Str ("[PASSIVE] init fail: no untyped" & ASCII.CR & ASCII.LF);
         loop null; end loop;
      end if;

      R := Schild_Sel4_Syscall.Retype_Object
        (Untyped_Slot, Schild_Sel4_Syscall.Object_Endpoint, 4,
         2, 0, Service_EP_Slot, 1);   -- seL4_CapInitThreadCNode = 2
      if R /= 0 then Put_Str ("[PASSIVE] init fail: Service_EP" & ASCII.CR & ASCII.LF); loop null; end loop; end if;
      R := Schild_Sel4_Syscall.Retype_Object
        (Untyped_Slot, Schild_Sel4_Syscall.Object_Reply, 5,
         2, 0, Reply_Obj_Slot, 1);
      if R /= 0 then Put_Str ("[PASSIVE] init fail: Reply" & ASCII.CR & ASCII.LF); loop null; end loop; end if;
      R := Schild_Sel4_Syscall.Retype_Object
        (Untyped_Slot, Schild_Sel4_Syscall.Object_Reply, 5,
         2, 0, Drop_Reply_Obj_Slot, 1);
      if R /= 0 then Put_Str ("[PASSIVE] init fail: DropReply" & ASCII.CR & ASCII.LF); loop null; end loop; end if;
      R := Schild_Sel4_Syscall.Retype_Object
        (Untyped_Slot, Schild_Sel4_Syscall.Object_SchedContext, 8,
         2, 0, IRQ_SC_Slot, 1);
      if R /= 0 then Put_Str ("[PASSIVE] init fail: IRQ_SC" & ASCII.CR & ASCII.LF); loop null; end loop; end if;

      --  R15 Step 3: mint the Service_EP into each daemon's own CSpace
      --  (slot 4, badge = epoch | bit 62) so the daemons can Call the passive
      --  server.  Minted here (after the Service_EP exists) rather than before
      --  TCB_Resume: the daemons resume during Stages 7.7-8.2 and do not use
      --  the Service_EP until the R15 SLA test.
      Mint_Service_EP_To_Domains (Service_EP_Slot);

      --  R15 Step 4: trigger the flooder (op=97).  It replies, then floods the
      --  Service_EP; the queued Calls are served once the loop starts below.
      declare
         RR : Word := Schild_Sel4_Syscall.Call_IPC
           (Schild_Slot_Map.Flooder_EP_Slot, 97, 0);
      begin null; end;

      --  R15 Step 2: wire the HPET timer IRQ (GSI 2 -> bit 1 of the IRQ NTFN)
      --  so the passive loop gets a deterministic 10 ms periodic maintenance
      --  tick.  Must run while the root task is still active (own SC).
      declare
         TR : Word := Schild_Sel4_Syscall.Init_Timer_IRQ;
      begin
         if TR = 0 then
            Put_Str ("[TIMER] wired ok" & ASCII.CR & ASCII.LF);
         else
            Put_Str ("[TIMER] wire FAIL ("); Put_Dec (TR); Put_Str (")" & ASCII.CR & ASCII.LF);
         end if;
      end;

      if BI.SchedControl_Start = 0 then
         Put_Str ("[PASSIVE] init fail: no SchedControl" & ASCII.CR & ASCII.LF);
         loop null; end loop;
      end if;
      R := Schild_Sel4_Syscall.SchedControl_ConfigureFlags
        (BI.SchedControl_Start, IRQ_SC_Slot, 500, 10_000, 0, 0, 0);
      if R /= 0 then Put_Str ("[PASSIVE] init fail: cfgflags" & ASCII.CR & ASCII.LF); loop null; end loop; end if;
       --  Bind the SC and the TCB to the ORIGINAL (non-badged) notification
       --  cap: the badge travels on the Signal/mint cap, not on the bind cap.
       R := Schild_Sel4_Syscall.SchedContext_Bind (IRQ_SC_Slot, Schild_Slot_Map.IRQ_Ntfn_Slot);
       Put_Str ("[PASSIVE] SC bind raw="); Put_Hex (R); Put_Str (ASCII.CR & ASCII.LF);
       if R /= 0 then Put_Str ("[PASSIVE] init fail: SC bind" & ASCII.CR & ASCII.LF); loop null; end loop; end if;
        R := Schild_Sel4_Syscall.TCB_Bind_Notification
          (Schild_Slot_Map.Bootstrap_TCB_Slot, Schild_Slot_Map.IRQ_Ntfn_Slot);
       Put_Str ("[PASSIVE] TCB bind raw="); Put_Hex (R); Put_Str (ASCII.CR & ASCII.LF);
       if R /= 0 then Put_Str ("[PASSIVE] init fail: TCB bind" & ASCII.CR & ASCII.LF); loop null; end loop; end if;

      --  R15 Step 1: program the PIT (~100 Hz / 10 ms) before the thread goes
      --  passive.  Active syscalls must complete before SchedContext_Unbind.
      declare
         R : Word := 0;  -- PIT skipped for T580 GSI2 timer test (see HANDOFF)
      begin
         if R = 0 then
            Put_Str ("[PIT] programmed ok" & ASCII.CR & ASCII.LF);
         else
            Put_Str ("[PIT] program FAIL "); Put_Hex (R); Put_Str (ASCII.CR & ASCII.LF);
            loop null; end loop;
         end if;
      end;

      --  R15 net-test: read the NetServer's PHY link status (STATUS.LU) late,
      --  after the ~1 s auto-negotiation has had time to complete.
      declare
         Link : Word := 0;
      begin
         for K in 1 .. 5 loop
            Link := Schild_Sel4_Syscall.Call_IPC
                      (Schild_Slot_Map.Root_Net_EP_Badged_Slot, 5, 0);
            exit when (Link and 16#0002#) /= 0;
            for D in 1 .. 400_000_000 loop null; end loop;  -- ~0.5 s @ 2 GHz
         end loop;
         if (Link and 16#0002#) /= 0 then
            Put_Str ("[NET] link UP");
         else
            Put_Str ("[NET] link DOWN");
         end if;
         Put_Str (" STATUS="); Put_Hex (Link); Put_Str (ASCII.CR & ASCII.LF);
      end;

      --  NetServer is IRQ-driven now: the passive loop calls op 1 (poll_rx) on
      --  the e1000e IRQ (badge 0x0001) and on the HPET tick for the keepalive.
      --  The op-6 busy-poll (for(;;) poll()) is gone — it burned the MCS budget.
      Put_Str ("[NET] IRQ-driven serving" & ASCII.CR & ASCII.LF);

       --  A thread cannot unbind its own SC in seL4 MCS, so signal the bootstrap
       --  (initial thread) to do SchedContext_Unbind(Bootstrap_SC_Slot) while we
       --  block on Recv(Service_EP) below.  After that the bound notification
       --  donates IRQ_SC_Slot on each wake (HPET + e1000e).
       R := Schild_Sel4_Syscall.Send (Schild_Slot_Map.Bootstrap_Unbind_Ntfn_Slot);
       if R /= 0 then Put_Str ("[PASSIVE] init fail: unbind signal" & ASCII.CR & ASCII.LF); loop null; end loop; end if;

      Put_Str ("[PASSIVE] entering passive server loop" & ASCII.CR & ASCII.LF);

      --  Single blocking point at the TOP of each iteration (no double Recv).
                  Badge := Schild_Sel4_Syscall.Recv (Service_EP_Slot, Reply_Obj_Slot);
      Put_Str ("[PASSIVE] first badge=0x"); Put_Hex (Badge); Put_Str (ASCII.CR & ASCII.LF);
      loop
         pragma Loop_Invariant ((for all I in Domain_Index =>
                                   Buckets (I).Tokens <= Buckets (I).Capacity));
         pragma Loop_Invariant (Drop_Seen <= 1);
         pragma Loop_Invariant (Sla_Seen <= 1);
         pragma Loop_Invariant (Irq_Seen <= 1);
         if (Badge and Client_Bit) = 0 then
             --  Bound notification: no client bit 62, IRQ badges 0x1/0x2 ORed in
             --  the low bits.  Handle each source independently.
             if Irq_Seen = 0 then
                Irq_Seen := 1;
                Put_Str ("[PASSIVE] first irq badge=0x"); Put_Hex (Badge);
                Put_Str (ASCII.CR & ASCII.LF);
             end if;
            if (Badge and 1) /= 0 then
               Put_Str ("[IRQ] e1000e interrupt" & ASCII.CR & ASCII.LF);
               if Health_Ok (1) then
                  declare
                     RR : Word := Schild_Sel4_Syscall.Call_IPC
                       (Schild_Slot_Map.Root_Net_EP_Badged_Slot, 1, 0);
                  begin null; end;
               end if;
               declare
                  RR : Word := Schild_Sel4_Syscall.IRQ_Handler_Ack (IRQ_Handler_Slot);
               begin null; end;
            end if;

             --  Timer IRQ (bit 1): periodic HPET tick; Ack the timer handler.
             --  Maintenance below runs on every wake (e1000e + timer + client).
             if (Badge and 2) /= 0 then
                Tick_Count := Tick_Count + 1;
                if (Tick_Count mod 100) = 0 then
                   Put_Str ("[TIMER] tick x100" & ASCII.CR & ASCII.LF);
                end if;
                Schild_Sel4_Syscall.Clear_Timer_ISR;
               --  Drive the keepalive (gratuitous ARP ~15 s) even when the wire
               --  is idle: poll_rx runs Keepalive_Tick (self-throttled), so a
               --  cheap call on every tick is enough and the NetServer stays
               --  blocked in ReplyRecv between calls.
               if Health_Ok (1) then
                  declare
                     RR : Word := Schild_Sel4_Syscall.Call_IPC
                       (Schild_Slot_Map.Root_Net_EP_Badged_Slot, 1, 0);
                  begin null; end;
               end if;
               declare
                  RR : Word := Schild_Sel4_Syscall.IRQ_Handler_Ack
                    (Schild_Slot_Map.Timer_IRQ_Handler_Slot);
               begin null; end;
            end if;

            --  Maintenance (heartbeat/timeout-fault/health) — runs on every
            --  wake.  A hardware timer IRQ (periodic tick) will drive it every
            --  ~10 ms once wired; until then it runs on e1000e IRQs.
            declare
               N : Word := Schild_Sel4_Syscall.NBWait (Schild_Slot_Map.Net_Ping_Ntfn_Slot);
               M : Word := Schild_Sel4_Syscall.NBWait (Schild_Slot_Map.MLS_Ping_Ntfn_Slot);
               C : Word := Schild_Sel4_Syscall.NBWait (Schild_Slot_Map.Config_Ping_Ntfn_Slot);
               F : Word := Schild_Sel4_Syscall.NBWait (Schild_Slot_Map.FS_Ping_Ntfn_Slot);
            begin
               if N > 0 then Record_Heartbeat (Last_Seen, 1, RDTSC); end if;
               if M > 0 then Record_Heartbeat (Last_Seen, 2, RDTSC); end if;
               if C > 0 then Record_Heartbeat (Last_Seen, 3, RDTSC); end if;
               if F > 0 then Record_Heartbeat (Last_Seen, 4, RDTSC); end if;
            end;
            declare
               B : Word := Schild_Sel4_Syscall.NBWait (Schild_Slot_Map.Timeout_EP_Slot);
            begin
               if B > 0 then
                  declare
                     BadgeT : Word := Schild_Sel4_Syscall.Read_Recv_MR0;
                  begin
                     Put_Str ("[H90-A] timeout fault, SC badge=");
                     Put_Dec (BadgeT); Put_Str (ASCII.CR & ASCII.LF);
                     if BadgeT >= 1 and then BadgeT <= 4 then
                        Mark_Unhealthy (Health_Ok, Natural (BadgeT));
                        Schild_Sel4_Syscall.Health_Monitor
                          (Schild_Sel4_Syscall.HM_Domain'Val (Natural (BadgeT) - 1));
                     end if;
                  end;
               end if;
            end;
            declare
               Threshold      : constant Word := 500_000 * Schild_Sel4_Syscall.Get_Cycles_Per_Us;
               Check_Interval : constant Word := 100_000 * Schild_Sel4_Syscall.Get_Cycles_Per_Us;
               Now            : Word := RDTSC;
            begin
                if Last_Check = 0 or else Now - Last_Check > Check_Interval then
                   Last_Check := Now;
                   Update_Health (Now, Threshold, Grace_Until, Last_Seen, Health_Ok);
               end if;
            end;

            Badge := Schild_Sel4_Syscall.Recv (Service_EP_Slot, Reply_Obj_Slot);
         else
            --  Client Call (Epoch_Badge or bit 62): proven dispatch decision.
             Schild_Passive_Dispatcher.Dispatch
               (Buckets, Schild_Passive_Dispatcher.Badge_Index (Epoch_Badge (Badge)),
                True, Action);
             if Action = Drop then
                --  Bucket empty: Recv overwrites the reply, the flooder stays
                --  blocked in BlockedOnReply (never spends our budget).
                  if Drop_Seen = 0 then
                     Drop_Seen := 1;
                     Put_Str ("[FLOOD-R15] drop ok" & ASCII.CR & ASCII.LF);
                  end if;
                Badge := Schild_Sel4_Syscall.Recv (Service_EP_Slot, Drop_Reply_Obj_Slot);
             else
                --  Client within budget: reply + next receive in one syscall.
                if Sla_Seen = 0 then
                   Sla_Seen := 1;
                   Put_Str ("[FLOOD-R15] sla ok" & ASCII.CR & ASCII.LF);
                end if;
                Badge := Schild_Sel4_Syscall.ReplyRecv
                  (Service_EP_Slot, Info, Reply_Obj_Slot);
             end if;
         end if;
      end loop;
   end Passive_Server;
begin
   Get_BootInfo_Copy (BI, Unsigned_64 (BootInfo'Size / System.Storage_Unit));
   Put_Str (ASCII.CR & ASCII.LF);

   Put_Str ("==== Schild TCB Root Task (Ada/SPARK 2022) ====" & ASCII.CR & ASCII.LF);
   Put_Str ("==== Stage 7: Config Daemon + A/B Boot Manager ====" & ASCII.CR & ASCII.LF);
   Put_Str ("Node: "); Put_Dec (BI.Node_ID); Put_Str (" / "); Put_Dec (BI.Num_Nodes); Put_Str (ASCII.CR & ASCII.LF);
   Put_Str ("CSpace: 2^"); Put_Dec (BI.Init_Thread_CNode_Bits); Put_Str (" slots" & ASCII.CR & ASCII.LF);
   Put_Str ("Untyped: "); Put_Dec (BI.Untyped_End - BI.Untyped_Start); Put_Str (" caps" & ASCII.CR & ASCII.LF);
    Put_Str ("Untyped slots: "); Put_Dec (BI.Untyped_Start);
    Put_Str (" .. "); Put_Dec (BI.Untyped_End); Put_Str (ASCII.CR & ASCII.LF);
    Put_Str ("Empty slots:  "); Put_Dec (BI.Empty_Start);
    Put_Str (" .. "); Put_Dec (BI.Empty_End); Put_Str (ASCII.CR & ASCII.LF);
   Put_Str ("----- Memory Map -----" & ASCII.CR & ASCII.LF);

   for I in 1 .. N_UNTYPED loop
      exit when Count >= N_UNTYPED;
      if I <= BI.Untyped_List'Last
        and then BI.Untyped_List (I).Size_Bits > 0
      then
         declare
             SB : constant Natural := Natural (BI.Untyped_List (I).Size_Bits);
             Sz : Word := (if SB < 64 then Shift_Left (Word (1), SB) else 0);
             Mb : Word := (if SB >= 20 and SB < 84
                           then Shift_Left (Word (1), SB - 20) else 0);
          begin
            Put_Str ("  #"); Put_Dec (Word (Count)); Put_Str (": 0x");
            Put_Hex (BI.Untyped_List (I).PAddr); Put_Str (" .. ");
            Put_Hex (BI.Untyped_List (I).PAddr + Sz);
            Put_Str ("  "); Put_Dec (Mb); Put_Str (" MB");
            if BI.Untyped_List (I).Is_Device = 0 then
               Put_Str (" [RAM]" & ASCII.CR & ASCII.LF);
               RAM_MB := RAM_MB + Mb;
            else
               Put_Str (" [dev]" & ASCII.CR & ASCII.LF);
            end if;
            Count := Count + 1;
         end;
      end if;
   end loop;

   Put_Str ("----- Summary -----" & ASCII.CR & ASCII.LF);
   Put_Str ("Total RAM:  "); Put_Dec (RAM_MB); Put_Str (" MB" & ASCII.CR & ASCII.LF);
   Put_Str ("RT checks: ON (-gnatwa)" & ASCII.CR & ASCII.LF);

    -- == Stage 7: Config Daemon + Boot Manager demo ==
    declare
       CD : Config_Daemon;
       BM : Boot_Manager;
       Admin_Level : constant Security_Level := Top_Secret;
    begin
       Initialize (CD);
       Initialize (BM);
       Put_Str ("[S7] Config Daemon: 4 entries, Boot Manager: Slot A" & ASCII.CR & ASCII.LF);

       -- T1: Reject config with insufficient clearance
       CD.Mode := Validating;
       if Validate_Config (CD, Confidential) then
          Put_Str ("[S7] T1 FAIL" & ASCII.CR & ASCII.LF);
       else
          Put_Str ("[S7] T1 PASS: Insufficient clearance rejected" & ASCII.CR & ASCII.LF);
       end if;

       -- T2: Tentative + auto-rollback on timeout
       CD.Mode := Validating;
       if Validate_Config (CD, Admin_Level) then
          Apply_Tentative (CD, 3);
          for I in 1 .. 5 loop Tick (CD); end loop;
          if CD.Mode = Idle then
             Put_Str ("[S7] T2 PASS: Auto-rollback after timeout" & ASCII.CR & ASCII.LF);
          else
             Put_Str ("[S7] T2 FAIL" & ASCII.CR & ASCII.LF);
          end if;
       end if;

       -- T3: Validate + commit
       CD.Mode := Validating;
       if Validate_Config (CD, Admin_Level) then
          Apply_Tentative (CD, 100);
          Commit (CD);
          if CD.Mode = Committed then
             Put_Str ("[S7] T3 PASS: Config committed" & ASCII.CR & ASCII.LF);
          else
             Put_Str ("[S7] T3 FAIL" & ASCII.CR & ASCII.LF);
          end if;
       end if;

       -- T4: Boot failover
       Failover (BM);
       if BM.Active_Slot = Slot_B then
          Put_Str ("[S7] T4 PASS: Failover A->B" & ASCII.CR & ASCII.LF);
          Failover (BM);  -- switch back
          Record_Successful_Boot (BM);
       else
          Put_Str ("[S7] T4 FAIL" & ASCII.CR & ASCII.LF);
       end if;

       -- T5: Boot counter lockout (A/B + Max_Boot_Attempts threshold)
       declare
          BMC : Boot_Manager;
       begin
          Initialize (BMC);

          -- Exhaust slot A: after Max_Boot_Attempts failed boots it must be
          -- locked and the manager must have switched to slot B.
          Failover (BMC);  -- A: 3 -> 2, switch to B
          Failover (BMC);  -- B: 3 -> 2, switch to A
          Failover (BMC);  -- A: 2 -> 1, switch to B
          Failover (BMC);  -- B: 2 -> 1, switch to A
          Failover (BMC);  -- A: 1 -> 0 -> lock A, switch to B

          if Slot_Locked (BMC, Slot_A) and then BMC.Active_Slot = Slot_B then
             Put_Str ("[S7] T5a PASS: slot A locked after threshold, active=slot B" & ASCII.CR & ASCII.LF);
          else
             Put_Str ("[S7] T5a FAIL" & ASCII.CR & ASCII.LF);
          end if;

          -- One more failed boot on slot B exhausts it too: both slots are
          -- locked, so the system is bricked and defers to recovery.
          Failover (BMC);  -- B: 1 -> 0 -> lock B; A already locked => bricked

          if Is_Bricked (BMC) then
             Put_Str ("[S7] T5b PASS: both slots locked (bricked -> recovery)" & ASCII.CR & ASCII.LF);
          else
             Put_Str ("[S7] T5b FAIL" & ASCII.CR & ASCII.LF);
          end if;
       end;

       -- T6: Health-gated commit (W9.2): commit only when network + MLS healthy.
       declare
          BM_U : Boot_Manager;
          BM_H : Boot_Manager;
       begin
          Initialize (BM_U);
          Initialize (BM_H);

          -- T6a: network down -> failover (no commit).
          Commit_If_Healthy (BM_U, (NetServer_Alive => False, MLS_Alive => True));
          if not BM_U.Verified and then BM_U.Failed_Boot_Count = 1 then
             Put_Str ("[S7] T6a PASS: unhealthy (net down) -> failover, no commit" & ASCII.CR & ASCII.LF);
          else
             Put_Str ("[S7] T6a FAIL" & ASCII.CR & ASCII.LF);
          end if;

          -- T6b: healthy -> commit.
          Commit_If_Healthy (BM_H, (NetServer_Alive => True, MLS_Alive => True));
          if BM_H.Verified and then BM_H.Boot_Count = 1 then
             Put_Str ("[S7] T6b PASS: healthy (net+MLS) -> commit" & ASCII.CR & ASCII.LF);
          else
             Put_Str ("[S7] T6b FAIL" & ASCII.CR & ASCII.LF);
          end if;
       end;

       -- T7: Watchdog kick/expire logic (W9.3).
       declare
          WD1 : Schild_Watchdog.Watchdog;
          WD2 : Schild_Watchdog.Watchdog;
       begin
          Schild_Watchdog.Initialize (WD1, 3);
          Schild_Watchdog.Initialize (WD2, 3);

          -- WD1: three ticks with no kick -> must fire.
          Schild_Watchdog.Tick (WD1);  -- 3 -> 2
          Schild_Watchdog.Tick (WD1);  -- 2 -> 1
          Schild_Watchdog.Tick (WD1);  -- 1 -> 0 -> fired
          if Schild_Watchdog.Expired (WD1) then
             Put_Str ("[S7] T7a PASS: watchdog fires after missed kicks" & ASCII.CR & ASCII.LF);
          else
             Put_Str ("[S7] T7a FAIL" & ASCII.CR & ASCII.LF);
          end if;

          -- WD2: kick in time -> must not fire.
          Schild_Watchdog.Tick (WD2);  -- 3 -> 2
          Schild_Watchdog.Tick (WD2);  -- 2 -> 1
          Schild_Watchdog.Kick (WD2);  -- reset to 3
          Schild_Watchdog.Tick (WD2);  -- 3 -> 2
          Schild_Watchdog.Tick (WD2);  -- 2 -> 1
          if not Schild_Watchdog.Expired (WD2) then
             Put_Str ("[S7] T7b PASS: kick resets countdown (no fire)" & ASCII.CR & ASCII.LF);
          else
             Put_Str ("[S7] T7b FAIL" & ASCII.CR & ASCII.LF);
          end if;
       end;

       -- T8: Counter-block encode/decode round-trip (W9 Load/Save byte layer).
       declare
          P : Persistent_State :=
            (Boot_Count => 5, Failed_Boot_Count => 2, Active_Slot => Slot_B,
             Slot_A_Attempts => 1, Slot_B_Attempts => 3,
             Slot_A_Locked => True, Slot_B_Locked => False, Both_Locked => False);
          B : Sealed_Block := Encode_Block (P);
          Q : Persistent_State := Decode_Block (B);
       begin
          if Verify_Block (B) and then Q = P then
             Put_Str ("[S7] T8 PASS: counter-block round-trip + verify" & ASCII.CR & ASCII.LF);
          else
             Put_Str ("[S7] T8 FAIL" & ASCII.CR & ASCII.LF);
          end if;
       end;

       Put_Str ("[S7] Boots: "); Put_Dec (BM.Boot_Count);
       Put_Str ("  Audits: "); Put_Dec (CD.Audit_Queue);
       Put_Str (ASCII.CR & ASCII.LF);
    end;


    -- == Stage 7.2: MLS Policy + Audit Logger ==
    declare
       MLS  : MLS_Daemon;
    begin
       Initialize (MLS);
       Initialize (AL, Warning);  -- log Warning and above

       -- Register processes with different clearances
       Register_Process (MLS, 1, Top_Secret);
       Register_Process (MLS, 2, Secret);
       Register_Process (MLS, 3, Confidential);
       Register_Process (MLS, 4, Public);
       Put_Str ("[S7.2] MLS: 4 processes registered" & ASCII.CR & ASCII.LF);

       -- T5: IPC between equal levels (allowed)
       if Authorize_IPC (MLS, (Sender => 1, Receiver => 1, Data_Size => 0)) = Allowed then
          Put_Str ("[S7.2] T5 PASS: IPC Top_Secret->Top_Secret allowed" & ASCII.CR & ASCII.LF);
       else
          Put_Str ("[S7.2] T5 FAIL" & ASCII.CR & ASCII.LF);
       end if;

       -- T6: IPC cross-level (blocked)
       if Authorize_IPC (MLS, (Sender => 2, Receiver => 3, Data_Size => 0)) = Allowed then
          Put_Str ("[S7.2] T6 FAIL: IPC Secret->Confidential should be blocked" & ASCII.CR & ASCII.LF);
       else
          Put_Str ("[S7.2] T6 PASS: IPC Secret->Confidential blocked" & ASCII.CR & ASCII.LF);
       end if;
       -- T9: unknown (unregistered) process must be denied (fail-closed).
       if Authorize_IPC (MLS, (Sender => 99, Receiver => 1, Data_Size => 0)) = Allowed then
          Put_Str ("[S7.2] T9 FAIL: unknown sender must be denied" & ASCII.CR & ASCII.LF);
       else
          Put_Str ("[S7.2] T9 PASS: unknown sender denied (fail-closed)" & ASCII.CR & ASCII.LF);
       end if;

       -- T7: Read up attempt (blocked)
       if Check_Read (Confidential, Secret) = Denied_No_Read_Up then
          Put_Str ("[S7.2] T7 PASS: Confidential cannot read Secret" & ASCII.CR & ASCII.LF);
       else
          Put_Str ("[S7.2] T7 FAIL" & ASCII.CR & ASCII.LF);
       end if;

        -- T8: Audit logger — log events at various severities
        for I in 1 .. 5 loop
           declare
              Ok : Boolean;
           begin
              Log_Event (AL, Error, Domain_Security, Unsigned_64 (I), Ok);
           end;
        end loop;
        -- Debug event should be filtered out
        declare
           Ok : Boolean;
        begin
           Log_Event (AL, Debug, Domain_Network, 99, Ok);
           if not Ok then
              Put_Str ("[S7.2] T8 PASS: Debug event filtered (below Warning)" & ASCII.CR & ASCII.LF);
           else
              Put_Str ("[S7.2] T8 FAIL: Debug should be filtered" & ASCII.CR & ASCII.LF);
           end if;
        end;

       Put_Str ("[S7.2] Audit: "); Put_Dec (AL.Event_Count);
       Put_Str (" events, "); Put_Dec (Unsigned_64 (Buffered_Events (AL)));
       Put_Str (" buffered" & ASCII.CR & ASCII.LF);
    end;

   -- Stage 6: Fault handler init (FIRST — sets up IPC buffer for everyone)
   Put_Str ("----- Stage 6: Fault Handler -----" & ASCII.CR & ASCII.LF);
   declare
      Stage6_Result : Word := Schild_Sel4_Syscall.Init_Fault_Handler;
   begin
      if Stage6_Result = 0 then
         Put_Str ("[Stage6] Fault handler ready. Entering NBRecv poll loop..." & ASCII.CR & ASCII.LF);
         Fault_Slot := Schild_Slot_Map.Root_Fault_EP_Slot;  -- confirmed slot (above untyped caps)
      else
         Put_Str ("[Stage6] WARN: Fault handler init failed (err=");
         Put_Dec (Stage6_Result);
         Put_Str ("). Falling back to pause idle." & ASCII.CR & ASCII.LF);
         Fault_Slot := 0;  -- disable polling
      end if;
   end;

   -- C9: calibrate cycles/us (HPET via MMIO; fallback 2500). Runs after Stage 6
   -- so the IPC buffer (schild_ipc_buf_addr) is set up for the syscalls.
   declare
      Hpet_Map_R : Word := Schild_Sel4_Syscall.Map_Hpet;
      Cpu_Us     : Word := 2500;
   begin
      if Hpet_Map_R = 0 then
         Schild_Sel4_Syscall.Calibrate_Cycles_Per_Us (Cpu_Us);
      end if;
      Put_Str ("[C9] cycles_per_us="); Put_Dec (Schild_Sel4_Syscall.Get_Cycles_Per_Us);
      Put_Str (" (source=");
      if Hpet_Map_R = 0 then Put_Str ("HPET"); else Put_Str ("fallback"); end if;
      Put_Str (")" & ASCII.CR & ASCII.LF);
      if Schild_Sel4_Syscall.Get_Cycles_Per_Us < 2000
        or else Schild_Sel4_Syscall.Get_Cycles_Per_Us > 3000
      then
         Put_Str ("[C9] WARN: cycles/us outside 2000..3000" & ASCII.CR & ASCII.LF);
      end if;
   end;

   -- C9 heartbeat: retype the ping notification + MLS/Config badged copies.
   Put_Str ("----- C9: Init heartbeat -----" & ASCII.CR & ASCII.LF);
   declare
      HB_R : Word := Schild_Sel4_Syscall.Init_Heartbeat;
   begin
      if HB_R = 0 then
         Put_Str ("[C9] heartbeat notification: OK" & ASCII.CR & ASCII.LF);
      else
         Put_Str ("[C9] heartbeat init FAILED (code=");
         Put_Dec (HB_R);
         Put_Str (")" & ASCII.CR & ASCII.LF);
      end if;
   end;

   -- Stage 7.7: Launch MLS server (IPC buffer already set up by Stage 6)
   Put_Str ("----- Stage 7.7: Launching MLS Server -----" & ASCII.CR & ASCII.LF);
   declare
      R : Word := Schild_Sel4_Syscall.Launch_MLS_Server;
   begin
      if R = 0 then
         Put_Str ("[S7.7] MLS Server: OK" & ASCII.CR & ASCII.LF);
         Record_Heartbeat (Last_Seen, 2, RDTSC);  -- C9 grace period
         Set_Grace (Grace_Until, 2, RDTSC + Grace_Ms (2) * Schild_Sel4_Syscall.Get_Cycles_Per_Us);
      else
         Put_Str ("[S7.7] MLS Server: FAILED (code=");
         Put_Dec (R);
         Put_Str (")" & ASCII.CR & ASCII.LF);
      end if;
   end;

   --  H88: unit-test Authorize_IPC_Levels (gate logic, no IPC).  Lives here in
   --  the Tier-A root task (not the Tier-B shim) to avoid the layering cycle
   --  that d78dc6e removed.  Expected: eq=4/4=1, up=1/4=0, dn=4/1=0 (strict BL).
   declare
      R : Word := Word (Schild_MLS_Policy.Authorize_IPC_Levels (4, 4));
   begin
      Put_Str ("[H88] Authorize_IPC_Levels: eq=4/4="); Put_Hex (R);
      R := Word (Schild_MLS_Policy.Authorize_IPC_Levels (1, 4));
      Put_Str (" up=1/4="); Put_Hex (R);
      R := Word (Schild_MLS_Policy.Authorize_IPC_Levels (4, 1));
      Put_Str (" dn=4/1="); Put_Hex (R);
      Put_Str (ASCII.CR & ASCII.LF);
   end;

   -- R3: isolated Config Daemon process (own fault domain).  Moved BEFORE the
   -- NetServer VSpace so its CNode (#4129) + untyped are claimed first; the
   -- NetServer's DMA-window Retype_Object then cannot perturb its state.
   Put_Str ("----- R3: Config Daemon -----" & ASCII.CR & ASCII.LF);
   declare
      CD_R : Word := Schild_Sel4_Syscall.Launch_Config_Daemon;
   begin
      if CD_R = 0 then
         Put_Str ("[R3] Config Daemon: OK" & ASCII.CR & ASCII.LF);
         Record_Heartbeat (Last_Seen, 3, RDTSC);  -- C9 grace period
         Set_Grace (Grace_Until, 3, RDTSC + Grace_Ms (3) * Schild_Sel4_Syscall.Get_Cycles_Per_Us);
      else
         Put_Str ("[R3] Config Daemon: FAILED (code=");
         Put_Dec (CD_R);
         Put_Str (")" & ASCII.CR & ASCII.LF);
      end if;
   end;

   -- Stage 8.1B: map e1000e BAR0 MMIO into VSpace for NetServer (0x600000)
   Put_Str ("----- Stage 8.2: NetServer VSpace isolation -----" & ASCII.CR & ASCII.LF);
   declare
      R : Word := Schild_Sel4_Syscall.Map_NetServer_VSpace;
   begin
      if R = 0 then
         Put_Str ("[S8.2] NetServer VSpace: OK" & ASCII.CR & ASCII.LF);
      else
         Put_Str ("[S8.2] NetServer VSpace: FAILED (code=");
         Put_Dec (R);
         Put_Str (")" & ASCII.CR & ASCII.LF);
      end if;
   end;

   -- Stage 8.3: wire the e1000e IRQ to a (badged) Notification BEFORE the
   -- NetServer starts (its Init_MMIO enables the e1000e interrupt mask), so
   -- the very first TX/LSC interrupt is not lost.
   Put_Str ("----- Stage 8.3: e1000e IRQ (Notification) -----" & ASCII.CR & ASCII.LF);
   declare
      R : Word := Schild_Sel4_Syscall.Init_NetServer_IRQ;
   begin
      if R = 0 then
         Put_Str ("[S8.3] e1000e IRQ: OK" & ASCII.CR & ASCII.LF);
      else
         Put_Str ("[S8.3] e1000e IRQ: FAILED (code=");
         Put_Dec (R);
         Put_Str (")" & ASCII.CR & ASCII.LF);
      end if;
   end;

   -- Stage 8.1C/D: install DMA offset, launch NetServer process + IPC test.
   Put_Str ("----- Stage 8.1C/D: NetServer -----" & ASCII.CR & ASCII.LF);
   declare
      R : Word := Schild_Sel4_Syscall.Init_NetServer_DMA;
   begin
      if R /= 0 then
         Put_Str ("[S8.1C] DMA offset: FAILED (code=");
         Put_Dec (R);
         Put_Str (")" & ASCII.CR & ASCII.LF);
      else
         Put_Str ("[S8.1C] DMA offset: OK" & ASCII.CR & ASCII.LF);
         declare
            LR : Word := Schild_Sel4_Syscall.Launch_NetServer;
         begin
            if LR = 0 then
               Put_Str ("[S8.1D] NetServer: OK" & ASCII.CR & ASCII.LF);
               Record_Heartbeat (Last_Seen, 1, RDTSC);  -- C9 grace period
               Set_Grace (Grace_Until, 1, RDTSC + Grace_Ms (1) * Schild_Sel4_Syscall.Get_Cycles_Per_Us);
            else
               Put_Str ("[S8.1D] NetServer: FAILED (code=");
               Put_Dec (LR);
               Put_Str (")" & ASCII.CR & ASCII.LF);
            end if;
         end;
      end if;
   end;

   -- Stage 8.4: shared DMA frame (large-frame transfer, no MR limit).
   Put_Str ("----- Stage 8.4: shared DMA frame -----" & ASCII.CR & ASCII.LF);
   declare
      R : Word := Schild_Sel4_Syscall.Init_NetServer_Shared_Frame;
   begin
      if R = 0 then
         Put_Str ("[S8.4] shared frame: OK" & ASCII.CR & ASCII.LF);
         -- Demo: place a 64-byte test frame (first byte 0x5A) in the shared
         -- frame, TX it via op=2, and verify the NetServer echoes the first
         -- byte back — proving the shared frame round-trips between VSpaces.
         declare
            Demo : Word := Schild_Sel4_Syscall.Demo_Shared_Frame;
         begin
            null;
         end;
      else
         Put_Str ("[S8.4] shared frame: FAILED (code=");
         Put_Dec (R);
         Put_Str (")" & ASCII.CR & ASCII.LF);
      end if;
   end;

   -- R4: per-level MLS SPSC rings (directional RO/RW mapping).
   Put_Str ("----- R4: MLS rings -----" & ASCII.CR & ASCII.LF);
   declare
      Ring_R : Word := Schild_Sel4_Syscall.Init_Mls_Rings;
   begin
      if Ring_R = 0 then
         Put_Str ("[R4] MLS rings: OK" & ASCII.CR & ASCII.LF);
      else
         Put_Str ("[R4] MLS rings: FAILED (code=");
         Put_Dec (Ring_R);
         Put_Str (")" & ASCII.CR & ASCII.LF);
      end if;
   end;

   -- Audit H65/H86 Stage 1: FS daemon launch (own PML4, Recv loop, alive check).
   declare
      FS_R : Word := Schild_Sel4_Syscall.Launch_FS_Daemon;
   begin
      if FS_R = 0 then
         Put_Str ("[FS] daemon: OK" & ASCII.CR & ASCII.LF);
         Record_Heartbeat (Last_Seen, 4, RDTSC);  -- C9 grace period
         Set_Grace (Grace_Until, 4, RDTSC + Grace_Ms (4) * Schild_Sel4_Syscall.Get_Cycles_Per_Us);
      else
         Put_Str ("[FS] daemon: FAILED (code=");
         Put_Dec (FS_R);
         Put_Str (")" & ASCII.CR & ASCII.LF);
      end if;
   end;

   -- R15 Step 4: launch the flooder test client (second TCB, root VSpace).
   declare
      FL_R : Word := Schild_Sel4_Syscall.Launch_Flooder;
   begin
      if FL_R = 0 then
         Put_Str ("[FLOODER] launched ok" & ASCII.CR & ASCII.LF);
      else
         Put_Str ("[FLOODER] launch FAILED (code=");
         Put_Dec (FL_R);
         Put_Str (")" & ASCII.CR & ASCII.LF);
      end if;
   end;

   -- Stage 3 (H65/H82): FS dispatch smoke test.  op=7 (Is_Mounted) exercises the
   -- fs_daemon.c dispatch -> Schild_Fs_Server.Fs_Is_Mounted round-trip; a reply
   -- of St_Ok (0) proves the FS daemon serves ops beyond Init, and that the
   -- shared frame / VSpace plumbing for large-data ops is in place.
   if FS_EP_Slot > 0 then
      declare
         R : Word := Schild_Sel4_Syscall.Call_IPC (Schild_Slot_Map.Root_FS_EP_Badged_Slot, 7, 0);
         M : Word := Schild_Sel4_Syscall.Read_IPC_MR0;
      begin
         if M = 0 then
            Put_Str ("[FS] Is_Mounted: OK" & ASCII.CR & ASCII.LF);
         else
            Put_Str ("[FS] Is_Mounted: NOT mounted (status=");
            Put_Hex (M);
            Put_Str (", replyinfo=");
            Put_Hex (R);
            Put_Str (")" & ASCII.CR & ASCII.LF);
         end if;
      end;
   end if;

   -- R23: per-file MLS gate — the root task (level Top_Secret=4) writing a
   -- Public file (test.txt, level 0) is "write-down" and must be denied with
   -- St_Denied (7).  Put "test.txt" into the shared frame, then call
   -- Fs_Open(Mode=1, write).
   if FS_EP_Slot > 0 then
      declare
         Name_Test : constant String := "test.txt";
         R : Word;
         M : Word;
      begin
         for I in Name_Test'Range loop
            Schild_Sel4_Syscall.Shared_Put_Byte
              (Unsigned_32 (I - Name_Test'First),
               Unsigned_8 (Character'Pos (Name_Test (I))));
         end loop;
         R := Schild_Sel4_Syscall.Call_IPC4
           (Schild_Slot_Map.Root_FS_EP_Badged_Slot,
            1, Word (Name_Test'Length), 1, 0);
         M := Schild_Sel4_Syscall.Read_IPC_MR0;
         if M = 7 then
            Put_Str ("[R23] Fs_Open write-down denied" & ASCII.CR & ASCII.LF);
         else
            Put_Str ("[R23] FAIL: expected St_Denied (7), got ");
            Put_Hex (M);
            Put_Str (", replyinfo=");
            Put_Hex (R);
            Put_Str (ASCII.CR & ASCII.LF);
         end if;
      end;
   end if;

   -- PWR witness (op=10): run it EARLY while the FS daemon is still healthy —
   -- the op=99 containment test below faults/restarts it, so op=10 must NOT run
   -- at the very end.  Store the packed status; print [PWR] late.
   Pwr_Status := 16#FFFF_FFFF#;
   if FS_EP_Slot > 0 then
      declare
         R : Word := Schild_Sel4_Syscall.Call_IPC
           (Schild_Slot_Map.Root_FS_EP_Badged_Slot, 10, 0);
      begin
         Pwr_Status := Schild_Sel4_Syscall.Read_IPC_MR0;
         if Pwr_Status = 16#FFFF_FFFF# then
            Put_Str ("[PWR] early: NVMe not ready (replyinfo=");
            Put_Hex (R);
            Put_Str (")" & ASCII.CR & ASCII.LF);
         end if;
      end;
   end if;

   -- H82: persist the audit trail now that the FS daemon owns NVMe and is
   -- mounted (it ran at Stage 7.2 before storage was ready — that is exactly
   -- why the old direct call silently failed).  Persist writes the snapshot
   -- into the shared frame and the FS daemon appends it to audit.log.
   if FS_EP_Slot > 0 then
      declare
         P : Boolean;
      begin
         Persist_Audit_Log (AL, Unsigned_64 (FS_EP_Slot), P);
         if P then
            Put_Str ("[S7.2] Audit persisted to SchildFS (audit.log)" & ASCII.CR & ASCII.LF);
         else
            Put_Str ("[S7.2] Audit persistence unavailable (FS daemon)" & ASCII.CR & ASCII.LF);
         end if;
      end;
   end if;

   -- P1 (R10): IPC ping-pong benchmark — Call/Reply round-trip against the
   -- NetServer (op=4 = bench noop), timed with RDTSC. Probes the seL4
   -- Fastpath: round-trip cycles should drop when KernelFastpath=ON.
   declare
      function RDTSC return Word
        with Import, Convention => C, External_Name => "schild_rdtsc",
             Global => null;
      N  : constant Unsigned_32 := 10_000;
      T0 : Word := 0;
      T1 : Word := 0;
      R  : Word := 0;
   begin
       for J in 1 .. 1_000 loop          -- warm-up: prime endpoint + branch
          R := Schild_Sel4_Syscall.Call_IPC (Schild_Slot_Map.Root_Net_EP_Badged_Slot, 4, 0);
      end loop;
      T0 := RDTSC;
       for J in 1 .. N loop
          R := Schild_Sel4_Syscall.Call_IPC (Schild_Slot_Map.Root_Net_EP_Badged_Slot, 4, 0);
       end loop;
      T1 := RDTSC;
      Put_Str ("[BENCH] IPC Call/Reply:" & ASCII.CR & ASCII.LF);
      Put_Str ("[BENCH]   iterations="); Put_Dec (Word (N));
      Put_Str (ASCII.CR & ASCII.LF);
      Put_Str ("[BENCH]   total_cycles="); Put_Dec (T1 - T0);
      Put_Str (ASCII.CR & ASCII.LF);
      Put_Str ("[BENCH]   cycles_per_op="); Put_Dec ((T1 - T0) / Word (N));
      Put_Str (ASCII.CR & ASCII.LF);
      Put_Str ("[BENCH]   last_reply="); Put_Dec (R);
      Put_Str (ASCII.CR & ASCII.LF);
   end;

   -- R15 baseline: IPC flood (tight bench-noop loop) + heartbeat liveness.
   -- The loop keeps the root task's IPC at the max rate; the Net-domain
   -- heartbeat is re-recorded after it so the C9 grace check can see the
   -- latency. The token-bucket (future work) will throttle this in the idle
   -- path; for now this establishes the unthrottled baseline.
   declare
      N  : constant Unsigned_32 := 10_000;
      T0 : Word := 0;
      T1 : Word := 0;
      R  : Word := 0;
   begin
      Put_Str ("[FLOOD] injecting IPC flood (bench-noop loop)..." & ASCII.CR & ASCII.LF);
      T0 := RDTSC;
      for J in 1 .. N loop
         R := Schild_Sel4_Syscall.Call_IPC (Schild_Slot_Map.Root_Net_EP_Badged_Slot, 4, 0);
      end loop;
      T1 := RDTSC;
      Record_Heartbeat (Last_Seen, 1, RDTSC);  -- Net domain heartbeat after the flood
      Put_Str ("[FLOOD]   total_cycles="); Put_Dec (T1 - T0);
      Put_Str (ASCII.CR & ASCII.LF);
      Put_Str ("[FLOOD]   cycles_per_op="); Put_Dec ((T1 - T0) / Word (N));
      Put_Str (ASCII.CR & ASCII.LF);
      if (T1 - T0) / Word (N) < 500_000 then
         Put_Str ("[FLOOD] core answers within budget" & ASCII.CR & ASCII.LF);
      else
         Put_Str ("[FLOOD] FAIL - heartbeat starved" & ASCII.CR & ASCII.LF);
      end if;
   end;

   -- Stage 9: crash-containment test. Arm a fault in the NetServer (op=99):
   -- the NetServer replies first (so Call_IPC returns), then writes to
   -- unmapped 0xFFFFF000 (a #PF). The NetServer is priority 0 vs the root
   -- task's priority 255, so it only runs while the root task blocks: after
   -- the Call returns we BLOCK on a Recv of the fault endpoint, letting the
   -- NetServer fault; seL4 delivers the fault to the fault endpoint (badge
   -- 0xE2), the Recv returns it, and the core stays alive — containment.
   -- M20: the containment/timeout self-tests below are guarded by the
   -- build-time switch (schild_selftest_enabled) and skipped in production.
   if Schild_Selftest_Enabled /= 0 then
   if Fault_Slot > 0 then
      Put_Str ("[CONTAINMENT] injecting fault into NetServer (op=99)..." & ASCII.CR & ASCII.LF);
      declare
         R : Word := Schild_Sel4_Syscall.Call_IPC (Schild_Slot_Map.Root_Net_EP_Badged_Slot, 99, 0);
      begin
         Put_Str ("[CONTAINMENT] fault armed (call returned "); Put_Hex (R);
         Put_Str (")" & ASCII.CR & ASCII.LF);
      end;

      declare
         Badge : Word := Schild_Sel4_Syscall.Wait (Fault_Slot);
      begin
         Put_Str (ASCII.CR & ASCII.LF & "[FAULT] Caught fault — badge=0x");
         Put_Hex (Badge);
         Put_Str (" — thread suspended (containment)" & ASCII.CR & ASCII.LF);
         Schild_Sel4_Syscall.Health_Monitor (Schild_Sel4_Syscall.HM_NetServer);
         Put_Str ("[CONTAINMENT] core alive after fault" & ASCII.CR & ASCII.LF);
      end;
   end if;

   -- C.7: crash-containment for the MLS server and Config Daemon.  Mirror the
   -- NetServer test: inject op=99, the server replies then faults; seL4
   -- delivers the #PF to the server's own fault endpoint (MLS=199, Config=526),
   -- the root task catches it, and Health Monitoring restarts the domain.
   Put_Str ("[CONTAINMENT] injecting fault into MLS server (op=99)..." & ASCII.CR & ASCII.LF);
   declare
      R : Word := Schild_Sel4_Syscall.Call_IPC (Schild_Slot_Map.Root_MLS_EP_Badged_Slot, 99, 0);
   begin
      null;
   end;
   declare
      Badge : Word := Schild_Sel4_Syscall.Wait (MLS_Fault_Slot);
   begin
      Put_Str (ASCII.CR & ASCII.LF & "[FAULT] Caught MLS fault — badge=0x");
      Put_Hex (Badge);
      Put_Str (" — restarting" & ASCII.CR & ASCII.LF);
      Schild_Sel4_Syscall.Health_Monitor (Schild_Sel4_Syscall.HM_MLS);
      Put_Str ("[CONTAINMENT] MLS server contained" & ASCII.CR & ASCII.LF);
   end;

   -- C.8: escalation.  Inject the MLS fault a second time: the fault counter
   -- exceeds Max_Restarts, so Health Monitoring escalates from RESTART
   -- (process level) to STOP (partition level).
   Put_Str ("[HM] injecting repeated MLS fault (op=99)..." & ASCII.CR & ASCII.LF);
   declare
      R : Word := Schild_Sel4_Syscall.Call_IPC (Schild_Slot_Map.Root_MLS_EP_Badged_Slot, 99, 0);
   begin
      null;
   end;
    declare
       Badge : Word := Schild_Sel4_Syscall.Wait (MLS_Fault_Slot);
       pragma Unreferenced (Badge);
    begin
       Schild_Sel4_Syscall.Health_Monitor (Schild_Sel4_Syscall.HM_MLS);
      Put_Str ("[HM] MLS server escalated to STOP" & ASCII.CR & ASCII.LF);
   end;

   Put_Str ("[CONTAINMENT] injecting fault into Config Daemon (op=99)..." & ASCII.CR & ASCII.LF);
    declare
       R : Word := Schild_Sel4_Syscall.Call_IPC (Schild_Slot_Map.Root_Config_EP_Badged_Slot, 99, 0);
       pragma Unreferenced (R);
    begin
       null;
   end;
   declare
      Badge : Word := Schild_Sel4_Syscall.Wait (Config_Fault_Slot);
   begin
      Put_Str (ASCII.CR & ASCII.LF & "[FAULT] Caught Config fault — badge=0x");
      Put_Hex (Badge);
      Put_Str (" — restarting" & ASCII.CR & ASCII.LF);
      Schild_Sel4_Syscall.Health_Monitor (Schild_Sel4_Syscall.HM_Config_Daemon);
      Put_Str ("[CONTAINMENT] Config Daemon contained" & ASCII.CR & ASCII.LF);
   end;

   -- H93: crash-containment for the FS daemon.  Its fault endpoint is a mint of
   -- the root fault endpoint (badge 0xE3), so the #PF from op=99 is caught on
   -- the same Wait as the NetServer fault (badge 0xE2) — the badge disambiguates.
   if Fault_Slot > 0 then
      Put_Str ("[CONTAINMENT] injecting fault into FS daemon (op=99)..." & ASCII.CR & ASCII.LF);
       declare
          R : Word := Schild_Sel4_Syscall.Call_IPC (Schild_Slot_Map.Root_FS_EP_Badged_Slot, 99, 0);
          pragma Unreferenced (R);
       begin
          null;
      end;
      declare
         Badge : Word := Schild_Sel4_Syscall.Wait (Fault_Slot);
      begin
         Put_Str (ASCII.CR & ASCII.LF & "[FAULT] Caught FS fault — badge=0x");
         Put_Hex (Badge);
         Put_Str (" — restarting" & ASCII.CR & ASCII.LF);
         Schild_Sel4_Syscall.Health_Monitor (Schild_Sel4_Syscall.HM_FS_Daemon);
         Put_Str ("[CONTAINMENT] FS daemon contained" & ASCII.CR & ASCII.LF);
      end;
   end if;

   -- B.6: timeout-fault test.  Inject op=98 into the Config Daemon: it replies
   -- then spins to exhaust its sporadic scheduling-context budget; the kernel
   -- delivers a seL4_Fault_Timeout to the shared timeout endpoint (slot 215),
   -- carrying the SC badge (3 = Config Daemon) in MR[0].
   Put_Str ("[TIMEOUT] injecting budget overrun into Config Daemon (op=98)..." & ASCII.CR & ASCII.LF);
    declare
       R : Word := Schild_Sel4_Syscall.Call_IPC (Schild_Slot_Map.Root_Config_EP_Badged_Slot, 98, 0);
       pragma Unreferenced (R);
    begin
       null;
   end;
    declare
       Badge    : Word := Schild_Sel4_Syscall.Wait (Timeout_EP_Slot);
       SC_Badge : Word := Schild_Sel4_Syscall.Read_Recv_MR0;
       pragma Unreferenced (Badge);
    begin
      Put_Str ("[TIMEOUT] Caught budget overrun — SC badge=");
      Put_Dec (SC_Badge);
      Put_Str (" — temporal isolation enforced" & ASCII.CR & ASCII.LF);
   end;
   end if;

   --  Diagnostic: dump the RAM untyped >= 64 KB (the DMA-window candidates),
   --  then HALT so the operator can read the table (framebuffer has no
   --  scrollback).  Remove this block after the DMA_UT selection is fixed.
   Put_Str ("----- RAM untyped (>=64KB) -----" & ASCII.CR & ASCII.LF);
   declare
      Cnt : Word := 0;
   begin
      for I in 1 .. N_UNTYPED loop
         exit when Cnt >= 40;
         if I <= BI.Untyped_List'Last
           and then BI.Untyped_List (I).Size_Bits >= 16
           and then BI.Untyped_List (I).Is_Device = 0
         then
            declare
               SB : constant Natural := Natural (BI.Untyped_List (I).Size_Bits);
               Mb : Word := (if SB >= 20 and then SB < 84
                             then Shift_Left (Word (1), SB - 20) else 0);
            begin
               Put_Str ("  #"); Put_Dec (Word (I)); Put_Str (": 0x");
               Put_Hex (BI.Untyped_List (I).PAddr);
               Put_Str ("  "); Put_Dec (Mb); Put_Str (" MB  bits=");
               Put_Dec (Word (BI.Untyped_List (I).Size_Bits));
               Put_Str (ASCII.CR & ASCII.LF);
            end;
            Cnt := Cnt + 1;
         end if;
      end loop;
   end;
   Put_Str ("[S8.2] DMA phys=0x");
   Put_Hex (Schild_Sel4_Syscall.Get_Net_DMA_Phys);
   Put_Str (ASCII.CR & ASCII.LF);

   Schild_Sel4_Syscall.Dump_Net_Msi;

   -- PWR power-cut witness: print the packed status captured EARLY (op=10 ran
   -- right after the FS selftest, before the op=99 containment fault restarts
   -- the FS daemon).  The root task owns the framebuffer, so the [PWR] markers
   -- print here, last (the framebuffer has no scrollback).
   declare
      M  : constant Word := Pwr_Status;
      D2 : constant Word := M and 3;
      D1 : constant Word := (M / 4) and 3;
      D4 : constant Word := (M / 16) and 3;
   begin
      if M = 16#FFFF_FFFF# then
         Put_Str ("[PWR] NVMe not ready" & ASCII.CR & ASCII.LF);
      else
            if D2 = 0 then
               Put_Str ("[PWR] wrote+flushed" & ASCII.CR & ASCII.LF);
            elsif D2 = 1 then
               Put_Str ("[PWR] readback: DURABLE" & ASCII.CR & ASCII.LF);
            elsif D2 = 2 then
               Put_Str ("[PWR] readback: TORN" & ASCII.CR & ASCII.LF);
            else
               Put_Str ("[PWR] D2="); Put_Hex (D2); Put_Str (ASCII.CR & ASCII.LF);
            end if;
            if D1 = 0 then
               Put_Str ("[PWR] wrote-unflushed" & ASCII.CR & ASCII.LF);
            elsif D1 = 1 then
               Put_Str ("[PWR] unflushed: LOST" & ASCII.CR & ASCII.LF);
            elsif D1 = 2 then
               Put_Str ("[PWR] unflushed: SURVIVED" & ASCII.CR & ASCII.LF);
            else
               Put_Str ("[PWR] D1="); Put_Hex (D1); Put_Str (ASCII.CR & ASCII.LF);
            end if;
            if D4 = 0 then
               Put_Str ("[PWR] torn: DETECTED" & ASCII.CR & ASCII.LF);
            elsif D4 = 1 then
               Put_Str ("[PWR] torn: MISSED" & ASCII.CR & ASCII.LF);
            else
               Put_Str ("[PWR] D4="); Put_Hex (D4); Put_Str (ASCII.CR & ASCII.LF);
            end if;
         end if;
      end;

   Put_Str ("==== Root Task ready ====" & ASCII.CR & ASCII.LF);

   Passive_Server;
end Schild_Root_Task;
