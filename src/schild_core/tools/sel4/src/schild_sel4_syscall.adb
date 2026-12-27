-- Copyright (C) 2026 Aleksandr Irganov
-- SPDX-License-Identifier: GPL-2.0-only

-- =============================================================================
-- Schild TCB — seL4 syscall thin bindings (body — Stage 6 fault handling)
-- =============================================================================

with Schild_Sel4_BootInfo; use Schild_Sel4_BootInfo;
with Schild_HM_Model;      use type Schild_HM_Model.HM_Action;
with Schild_Launch_Model;
with Schild_Elf_Loader;    use Schild_Elf_Loader;
with Schild_Platform_Config;

package body Schild_Sel4_Syscall
  with SPARK_Mode => Off
is
   procedure Put_String (S : String) is
   begin
      for I in S'Range loop
         Debug_Put_Char (Unsigned_32 (Character'Pos (S (I))));
      end loop;
   end Put_String;

   --  IPC-buffer VA saved right after Stage 6 reads it from the BootInfo frame.
   --  The fault-handler thread (and/or HPET mapping) clobbers the BootInfo page
   --  and the C global between Stage 6 and C9, so C9 re-reads 0; restore from
   --  this saved copy instead.
   Saved_IPC_Buf : Unsigned_64 := 0;
   function C_Get_IPC_Buffer return Unsigned_64;
   pragma Import (C, C_Get_IPC_Buffer, "schild_get_ipc_buf_addr");
   function C_Get_Apic_Id return Unsigned_64;
   pragma Import (C, C_Get_Apic_Id, "schild_get_apic_id");

   procedure Fault_Guard is
   begin
      --  Containment, not recovery: the fault message has already been consumed
      --  by the idle loop's NBRecv, and the faulted thread remains suspended on
      --  its fault notification while the root task keeps running. Full thread
      --  restart (TCBWriteRegisters + Resume) is the next step.
      null;
   end Fault_Guard;

   type BI_Access is access all BootInfo;
   function Get_BootInfo return BI_Access
     with Import, Convention => C, External_Name => "schild_get_bootinfo";

   CNode_Slot : constant Cap_Ref := 2;

   -- Root task's own VSpace: init VSpace (slot 3) in the direct boot, the
   -- bootstrap's new PML4 (Bootstrap_PML4_Slot) in the ELF-child boot.
   function Get_Root_VSpace return Cap_Ref is
      function Is_Elf_Child return Word
        with Import, Convention => C, External_Name => "schild_is_elf_child";
   begin
      if Is_Elf_Child /= 0 then
         return Bootstrap_PML4_Slot;
      else
         return 3;
      end if;
   end Get_Root_VSpace;

   -- Health Monitoring: per-domain restart state (populated at launch).
   Net_TCB_Cap : Cap_Ref := 0;
   Net_Entry    : Word := 0;
   Net_Stack    : Word := 0;
   MLS_TCB_Cap : Cap_Ref := 0;
   MLS_Entry    : Word := 0;
   MLS_Stack    : Word := 0;
   Cfg_TCB_Cap : Cap_Ref := 0;
   Cfg_Entry    : Word := 0;
   Cfg_Stack    : Word := 0;
   FS_TCB_Cap   : Cap_Ref := 0;
   FS_Entry     : Word := 0;
   FS_Stack     : Word := 0;

   -- ARINC 653 Health Monitoring: 3-level fault model.  The escalation
   -- decision logic (process RESTART -> partition STOP -> module IDLE) is
   -- factored into Schild_HM_Model (SPARK Level 4); only the mechanism
   -- (TCBWriteRegisters + TCBResume) remains here.
   HM_St : Schild_HM_Model.HM_State;

   -- Root-task orchestration launch model: tracks "launched exactly once" and
   -- fault/timeout endpoint assignment (SPARK Level 4, see Schild_Launch_Model).
   Launch_St : Schild_Launch_Model.Launch_State;

   procedure Health_Monitor (Domain : HM_Domain) is
      TCB : Cap_Ref := 0;
      Ent : Word := 0;
      Stk : Word := 0;
      M   : Schild_HM_Model.HM_Domain;
      Act : Schild_HM_Model.HM_Action;
   begin
      Put_String ("[HM] ");
      case Domain is
         when HM_NetServer =>
            TCB := Net_TCB_Cap; Ent := Net_Entry; Stk := Net_Stack;
            M := Schild_HM_Model.HM_NetServer;
            Put_String ("NetServer");
         when HM_MLS =>
            TCB := MLS_TCB_Cap; Ent := MLS_Entry; Stk := MLS_Stack;
            M := Schild_HM_Model.HM_MLS;
            Put_String ("MLS server");
         when HM_Config_Daemon =>
            TCB := Cfg_TCB_Cap; Ent := Cfg_Entry; Stk := Cfg_Stack;
            M := Schild_HM_Model.HM_Config_Daemon;
            Put_String ("Config Daemon");
         when HM_FS_Daemon =>
            TCB := FS_TCB_Cap; Ent := FS_Entry; Stk := FS_Stack;
            M := Schild_HM_Model.HM_FS_Daemon;
            Put_String ("FS daemon");
      end case;

      -- Escalation decision is delegated to the SPARK-proved state machine.
      Schild_HM_Model.Evaluate (HM_St, M, Act);

      case Act is
         when Schild_HM_Model.Restart =>
            -- process-level: RESTART.
            Put_String (" fault -> RESTART (process level)" & ASCII.CR & ASCII.LF);
            if TCB /= 0 then
               declare
                  R : Word := TCB_Write_Registers (TCB, Ent, Stk);
               begin
                  Put_String ("[HM]   TCBWriteRegisters="); Put_Hex (R);
                  Put_String (ASCII.CR & ASCII.LF);
               end;
               declare
                  R : Word := TCB_Resume (TCB);
               begin
                  Put_String ("[HM]   TCBResume="); Put_Hex (R);
                  Put_String (ASCII.CR & ASCII.LF);
               end;
               -- NetServer: re-send the init (op=0) after restart.  TCB_Resume
               -- re-runs netserver_main which blocks on Recv, but the NIC/stack
               -- init is NOT re-run unless the root task sends op=0 again.
               if Domain = HM_NetServer then
                  declare
                     R : Word := Call_IPC (Net_EP_Slot, 0, Net_DMA_Phys);
                  begin
                     Put_String ("[HM]   Net re-init="); Put_Hex (R);
                     Put_String (ASCII.CR & ASCII.LF);
                  end;
               end if;
            end if;
         when Schild_HM_Model.Stop |
              Schild_HM_Model.Module_Idle =>
            -- partition-level: STOP (leave suspended, do not restart).
            Put_String (" fault -> STOP (partition level, repeated fault)"
                        & ASCII.CR & ASCII.LF);
            -- module-level: every domain escalated -> module idle.
            if Act = Schild_HM_Model.Module_Idle then
               Put_String ("[HM] MODULE IDLE (all partitions stopped)"
                           & ASCII.CR & ASCII.LF);
            end if;
      end case;
   end Health_Monitor;

   -- =========================================================================
   -- ARINC 653 partition -> MCS scheduling-context budget mapping.
   --
   -- Each seL4 domain (a "partition") gets its own scheduling context with a
   -- distinct CPU budget, so a runaway server is pre-empted after its timeslice
   -- (budget == period, round-robin) or blocked until the next period
   -- (budget < period, sporadic — used by the B.6 timeout path).
   -- =========================================================================
   NetServer_Budget_Us : constant Word := 50_000;  -- network: largest slice
   NetServer_Period_Us : constant Word := 50_000;  -- round-robin
   MLS_Budget_Us       : constant Word := 2_000;  -- security decisions
   MLS_Period_Us       : constant Word := 2_000;  -- round-robin
   Config_Budget_Us    : constant Word := 5_000;  -- config: 5% CPU (1000us flaked on slow QEMU)
   Config_Period_Us    : constant Word := 100_000;  -- sporadic (5% CPU) -> B.6 timeout
   -- H90: the FS daemon drives NVMe by busy-wait polling (Fs_Init blocks in
   -- Read_Block loops), so it must run round-robin (budget == period).  A
   -- sporadic slice (5000/10000 = 50% CPU, the PRE_H86_CHECK mitigation) hangs
   -- the mount on QEMU: the pre-empted poll never observes the completion, so
   -- Call(init) never returns.  The real mitigation — a timeout on the
   -- Persist Call in the root task — belongs to Stage 3 (H90 stays open).
   FS_Budget_Us        : constant Word := 5_000;
   FS_Period_Us        : constant Word := 5_000;

   -- Shared timeout-fault endpoint (B.6): each domain's TCB points here; when a
   -- sporadic budget is exhausted the kernel delivers a seL4_Fault_Timeout
   -- carrying the SC badge (identifies the domain).  The slot itself is
   -- Timeout_EP_Slot from the package specification's slot map.

   -- SC badges delivered in a timeout fault's MR[0] to name the domain.
   NetServer_SC_Badge : constant Word := 1;
   MLS_SC_Badge       : constant Word := 2;
   Config_SC_Badge    : constant Word := 3;

   -- MCS: create + configure a scheduling context and a reply object for a new
   -- thread, then bind the SC to the TCB.  Budget/period are in microseconds;
   -- budget == period yields round-robin, budget < period yields a sporadic
   -- server (hard bound).  Returns 0 on success, or a non-zero stage code
   -- (1=SC retype, 2=reply retype, 3=ConfigureFlags, 4=Bind).
   function Setup_MCS_Thread
     (SchedControl : Cap_Ref;
      UT_SC        : Cap_Ref;
      UT_Reply     : Cap_Ref;
      SC_Slot      : Cap_Ref;
      Reply_Slot   : Cap_Ref;
      TCB_Slot     : Cap_Ref;
      Budget_Us    : Word;
      Period_Us    : Word;
      SC_Badge     : Word) return Word
   is
      R : Word;
   begin
      Put_String ("[MCS] SC@"); Put_Dec (SC_Slot);
      Put_String (" + Reply@"); Put_Dec (Reply_Slot);
      Put_String (" -> TCB@"); Put_Dec (TCB_Slot);
      Put_String (" budget="); Put_Dec (Budget_Us);
      Put_String (" period="); Put_Dec (Period_Us);
      Put_String (" badge="); Put_Dec (SC_Badge);
      Put_String ("..." & ASCII.CR & ASCII.LF);

      R := Retype_Object (UT_SC, Object_SchedContext, 7, CNode_Slot, 0, SC_Slot, 1);
      if R /= 0 then return 1; end if;

      R := Retype_Object (UT_Reply, Object_Reply, 0, CNode_Slot, 0, Reply_Slot, 1);
      if R /= 0 then return 2; end if;

      R := SchedControl_ConfigureFlags (SchedControl, SC_Slot,
                                        Budget_Us, Period_Us, 0, SC_Badge, 0);
      if R /= 0 then return 3; end if;

      R := SchedContext_Bind (SC_Slot, TCB_Slot);
      if R /= 0 then return 4; end if;

      -- Timeout endpoint: a budget overrun (sporadic) delivers a timeout fault
      -- here, letting the root task trigger Health Monitoring (B.6).
      R := TCB_Set_Timeout_Endpoint (TCB_Slot, Timeout_EP_Slot);
      if R /= 0 then return 5; end if;

      return 0;
   end Setup_MCS_Thread;

   -- ─── Stage 6: Fault Handler Initialization ───

   function Init_Fault_Handler return Word is
      -- Access BootInfo to find untyped memory
      BI : constant BI_Access := Get_BootInfo;

      -- seL4 standard slot assignments
      CNode_Slot          : constant Cap_Ref := 2;   -- seL4_CapInitThreadCNode
      -- The seL4 fault handler MUST be an ENDPOINT (not a notification):
      -- non-MCS sendFaultIPC() rejects a notification fault handler as a
      -- CapFault ("cap fault in send phase"). So we retype an endpoint here.
      Fault_EP_Slot       : constant Cap_Ref := Root_Fault_EP_Slot; -- our fault endpoint
      Min_Size_Bits       : constant Word := 20;     -- 1MB minimal (skip tiny RAM chunks)

   begin
      -- First: set schild_ipc_buf_addr via C (reads qword[4] from BI frame).
      -- This is CRITICAL — without it, set_mr/set_ec write to NULL+offset.
      declare
         function Get_BI_Frame return Word
           with Import, Convention => C, External_Name => "schild_get_bootinfo_frame";
         procedure Dump_Raw_BI (Frame : Word)
           with Import, Convention => C, External_Name => "schild_dump_raw_bootinfo";
      begin
         Dump_Raw_BI (Get_BI_Frame);
      end;
      Saved_IPC_Buf := C_Get_IPC_Buffer;
      Put_String ("[Stage6] saved ipcbuf=0x"); Put_Hex (Saved_IPC_Buf);
      Put_String (ASCII.CR & ASCII.LF);

      -- IPC buffer is already set up by the kernel during boot.
      -- No TCBSetIPCBuffer needed — the kernel's create_initial_thread
      -- correctly installs the IPC buffer frame cap at tcbBuffer.
      Put_String ("[Stage6] IPC buffer: kernel-managed, skipping TCBSetIPCBuffer" & ASCII.CR & ASCII.LF);
      Put_String ("[Stage6] Scanning for untyped region..." & ASCII.CR & ASCII.LF);

      -- Find first usable untyped region. Skip [0 .. 8 MiB): the 0..1 MiB BIOS
      -- region and the 1..8 MiB boot-reuse region (the kernel's discarded boot
      -- code). On the T580 the 4 MiB boot-reuse chunk at 0x400000 hangs when
      -- the first Retype resets it (resetUntypedCap memzero), so all kernel
      -- objects are retyped from the freemem (>= 8 MiB) instead.
      for I in 1 .. N_UNTYPED loop
         if BI.all.Untyped_List (I).Size_Bits > 0
           and then Word (BI.all.Untyped_List (I).Size_Bits) >= Min_Size_Bits
           and then BI.all.Untyped_List (I).PAddr >= 16#800000#
             and then BI.all.Untyped_List (I).PAddr <  16#20000000#  -- skip null-phys region
           and then BI.all.Untyped_List (I).Is_Device = 0  -- RAM only (kernel object)
         then
            declare
               Slot_Base    : Cap_Ref := BI.all.Untyped_Start + Word (I - 1);
               Region_Bits  : Word   := Word (BI.all.Untyped_List (I).Size_Bits);
               Addr         : Word   := BI.all.Untyped_List (I).PAddr;
               Result       : Word;
            begin
               -- Slot must be within our CSpace
               if Slot_Base >= BI.all.Untyped_End then
                  Put_String ("[Stage6] WARN: untyped slot out of range, skip" & ASCII.CR & ASCII.LF);
               else
                  Put_String ("[Stage6] Retyping untyped at 0x");
                  Put_Hex (Addr);
                  Put_String (" (size bits=");
                  Put_Dec (Region_Bits);
                  Put_String (") -> Endpoint at slot ");
                  Put_Dec (Fault_EP_Slot);
                  Put_String (ASCII.CR & ASCII.LF);

                  Result := Retype_Object
                    (Untyped_Cap => Slot_Base,
                     Object_Type => Object_Endpoint,   -- seL4_EndpointObject (fault handler must be an endpoint)
                     Size_Bits   => 0,
                     Root_CNode  => CNode_Slot,
                     Node_Depth  => 0,   -- use root CNode directly
                     Dest_Slot   => Fault_EP_Slot,
                     Num_Objects => 1);
                  Put_String ("[Stage6] UntypedRetype -> raw=0x");
                  Put_Hex (Result);
                  Put_String (ASCII.CR & ASCII.LF);

                  -- B.6: shared timeout-fault endpoint (budget overrun -> HM).
                  Result := Retype_Object
                    (Untyped_Cap => Slot_Base,
                     Object_Type => Object_Endpoint,
                     Size_Bits   => 0,
                     Root_CNode  => CNode_Slot,
                     Node_Depth  => 0,
                     Dest_Slot   => Timeout_EP_Slot,
                     Num_Objects => 1);
                  Put_String ("[Stage6] Timeout endpoint @4115 -> raw=0x");
                  Put_Hex (Result);
                  Put_String (ASCII.CR & ASCII.LF);

                  -- Record the shared timeout-fault endpoint in the launch model
                  -- (must be bound before any domain launches).
                  Schild_Launch_Model.Bind_Timeout_EP
                    (Launch_St, Natural (Timeout_EP_Slot));

                  -- Stage 6.1: Bind notification as TCB fault handler
                  Put_String ("[Stage6] Binding fault handler (TCBSetSpace)..."
                              & ASCII.CR & ASCII.LF);
                  declare
                     TCB_Slot     : constant Cap_Ref := 1;   -- seL4_CapInitThreadTCB
                     VSpace_Slot  : constant Cap_Ref := Get_Root_VSpace;   -- seL4_CapInitThreadVSpace
                     Bind_Result  : Word;
                  begin
                     Bind_Result := TCB_Set_Fault_Handler
                       (TCB_Cap      => TCB_Slot,
                        Fault_EP     => Fault_EP_Slot,
                        CSpace_Root  => CNode_Slot,
                        CSpace_Data  => 0,
                        VSpace_Root  => VSpace_Slot,
                        VSpace_Data  => 0);
                     Put_String ("[Stage6] TCBSetSpace -> raw=0x");
                     Put_Hex (Bind_Result);
                     Put_String (ASCII.CR & ASCII.LF);
                  end;

                  Put_String ("[Stage6] Fault handler initialized — endpoint at slot "
                              & ASCII.CR & ASCII.LF);
                  return 0;
               end if;
            end;
         end if;
      end loop;

      Put_String ("[Stage6] ERROR: no suitable untyped region found!" & ASCII.CR & ASCII.LF);
      return 1;
   end Init_Fault_Handler;

   --  C9 heartbeat: retype the shared ping notification + badged copies for the
   --  MLS/Config daemons (they run in the root CNode). Net/FS mint their own
   --  CPtr=2 into their CSpace inside Launch_NetServer / Launch_FS_Daemon.
   function Init_Heartbeat return Word is
      BI            : constant BI_Access := Get_BootInfo;
       Min_Size_Bits : constant Word := 24;  -- >= 16 MB: skip the 8 MB low region
                                              -- (0x08000000, bits=23) that Stage 6
                                              -- already consumed for its Endpoint.
      Depth         : constant Word := 64;   -- root CNode depth (wordBits)
      UT : Cap_Ref := 0;
      R  : Word;
      Found_I : Word := 0;
   begin
      for I in 1 .. N_UNTYPED loop
         if BI.all.Untyped_List (I).Size_Bits > 0
            and then Word (BI.all.Untyped_List (I).Size_Bits) >= Min_Size_Bits
            and then BI.all.Untyped_List (I).PAddr >= 16#1000_0000#  -- >= 256 MB
            and then BI.all.Untyped_List (I).Is_Device = 0
         then
            UT := BI.all.Untyped_Start + Word (I - 1);
            Found_I := Word (I);
            exit;
         end if;
      end loop;
      if UT = 0 then
         Put_String ("[C9] heartbeat: no RAM untyped >= 8MB" & ASCII.CR & ASCII.LF);
         return 1;
      end if;
      Put_String ("[C9] heartbeat: idx="); Put_Dec (Found_I);
      Put_String (" paddr=0x"); Put_Hex (BI.all.Untyped_List (Integer (Found_I)).PAddr);
      Put_String (" bits="); Put_Dec (Word (BI.all.Untyped_List (Integer (Found_I)).Size_Bits));
      Put_String (" UT="); Put_Dec (UT);
      Put_String (" untyped_start="); Put_Dec (BI.all.Untyped_Start);
      Put_String (ASCII.CR & ASCII.LF);
      Put_String ("[C9] dest="); Put_Dec (Net_Ping_Ntfn_Slot);
      Put_String (" empty="); Put_Dec (BI.all.Empty_Start);
      Put_String (".."); Put_Dec (BI.all.Empty_End);
      Put_String (" untyped_end="); Put_Dec (BI.all.Untyped_End);
      Put_String (" cnode="); Put_Dec (CNode_Slot);
      Put_String (" ipcbuf=0x"); Put_Hex (C_Get_IPC_Buffer);
      Put_String (ASCII.CR & ASCII.LF);

      --  Restore the IPC buffer from the value saved at Stage 6 (before the
      --  fault-handler / HPET-mapping path clobbered the BootInfo + C global).
      declare
         procedure Set_IPC_Buf (Addr : Unsigned_64)
           with Import, Convention => C, External_Name => "schild_set_ipc_buf_addr";
      begin
         Set_IPC_Buf (Saved_IPC_Buf);
      end;
      Put_String ("[C9] ipcbuf restored=0x"); Put_Hex (C_Get_IPC_Buffer);
      Put_String (ASCII.CR & ASCII.LF);

      declare
      begin
         R := Retype_Object (UT, Object_Notification, 0, CNode_Slot, 0, Net_Ping_Ntfn_Slot, 1);
      exception
         when others =>
            Put_String ("[C9] retype1 EXC caught" & ASCII.CR & ASCII.LF);
            return 99;
      end;
      Put_String ("[C9] retype1 raw="); Put_Hex (R); Put_String (ASCII.CR & ASCII.LF);
      if R /= 0 then return 2; end if;
      R := Retype_Object (UT, Object_Notification, 0, CNode_Slot, 0, MLS_Ping_Ntfn_Slot, 1);
      if R /= 0 then return 3; end if;
      R := Retype_Object (UT, Object_Notification, 0, CNode_Slot, 0, Config_Ping_Ntfn_Slot, 1);
      if R /= 0 then return 4; end if;
      R := Retype_Object (UT, Object_Notification, 0, CNode_Slot, 0, FS_Ping_Ntfn_Slot, 1);
      if R /= 0 then return 5; end if;

      -- Badged copies (badge=1) for MLS/Config in the root CNode.
      R := CNode_Mint (CNode_Slot, MLS_Ping_Ntfn_Badged_Slot, Depth,
                       CNode_Slot, MLS_Ping_Ntfn_Slot, Depth, 16#F#, 1);
      Put_String ("[C9] mint1 raw="); Put_Hex (R); Put_String (ASCII.CR & ASCII.LF);
      if R /= 0 then return 6; end if;
      R := CNode_Mint (CNode_Slot, Config_Ping_Ntfn_Badged_Slot, Depth,
                       CNode_Slot, Config_Ping_Ntfn_Slot, Depth, 16#F#, 1);
      if R /= 0 then return 7; end if;
      return 0;
   end Init_Heartbeat;

   -- C9: Cycles_Per_Us_Stored lives in the spec (spec-visible + initialized);
   -- Get_Cycles_Per_Us is an expression function over it.
   function Get_Cycles_Per_Us return Word is (Cycles_Per_Us_Stored);

   -- C9: map the HPET frame (0xFED00000) at 0x07F00000 via the device-untyped
   -- offset pattern (same as Map_Nvme_Into_FS).
   function Map_Hpet return Word is
      BI         : constant BI_Access := Get_BootInfo;
      Hpet_Phys  : constant Word := 16#FED0_0000#;
      Hpet_VAddr : constant Word := 16#4C2000#;
      Dev_UT     : Cap_Ref := 0;
      Rem_Start  : Word := 0;
      Off_Frames : Word := 0;
      Created    : Word := 0;
      Slot       : Cap_Ref := Hpet_Frame_Slot;
      R          : Word;
   begin
      for I in 1 .. N_UNTYPED loop
         if BI.all.Untyped_List (I).Size_Bits > 0
           and then BI.all.Untyped_List (I).Is_Device = 1
           and then BI.all.Untyped_List (I).Size_Bits < 64
         then
            declare
               P  : constant Word := BI.all.Untyped_List (I).PAddr;
               NB : constant Word := Word (BI.all.Untyped_List (I).Size_Bits);
               Sz : constant Word := Shift_Left (Word (1), Natural (NB));
            begin
               if P <= Hpet_Phys and then Hpet_Phys < P + Sz then
                  Dev_UT    := BI.all.Untyped_Start + Word (I - 1);
                  Rem_Start := P;
                  exit;
               end if;
            end;
         end if;
      end loop;
      if Dev_UT = 0 then
         Put_String ("[C9] HPET: no device-untyped" & ASCII.CR & ASCII.LF);
         return 1;
      end if;

      Off_Frames := (Hpet_Phys - Rem_Start) / 16#1000#;
      while Created < Off_Frames + 1 loop
         declare
            Chunk : constant Word := Word'Min (256, Off_Frames + 1 - Created);
         begin
            R := Retype_Object (Dev_UT, Object_Frame, 12, CNode_Slot, 0, Slot, Chunk);
            if R /= 0 then
               Put_String ("[C9] HPET retype FAIL "); Put_Hex (R);
               Put_String (ASCII.CR & ASCII.LF);
               return 2;
            end if;
            Created := Created + Chunk;
            Slot    := Slot + Chunk;
         end;
      end loop;

      R := Page_Map (Hpet_Frame_Slot + Off_Frames, Get_Root_VSpace, Hpet_VAddr);
      if R /= 0 then
         Put_String ("[C9] HPET map FAIL "); Put_Hex (R);
         Put_String (ASCII.CR & ASCII.LF);
         return 3;
      end if;

      Put_String ("[C9] HPET mapped @0x"); Put_Hex (Hpet_VAddr);
      Put_String (ASCII.CR & ASCII.LF);
      return 0;
   end Map_Hpet;

   -- Map the LAPIC frame (0xFEE00000) at 0x4C3000 for the IRR diagnostic.
   function Map_Lapic return Word is
      BI          : constant BI_Access := Get_BootInfo;
      Lapic_Phys  : constant Word := 16#FEE0_0000#;
      Lapic_VAddr : constant Word := 16#4C3000#;
      Dev_UT      : Cap_Ref := 0;
      Rem_Start   : Word := 0;
      Off_Frames  : Word := 0;
      Created     : Word := 0;
      Slot        : Cap_Ref := Lapic_Frame_Slot;
      R           : Word;
   begin
      for I in 1 .. N_UNTYPED loop
         if BI.all.Untyped_List (I).Size_Bits > 0
           and then BI.all.Untyped_List (I).Is_Device = 1
           and then BI.all.Untyped_List (I).Size_Bits < 64
         then
            declare
               P  : constant Word := BI.all.Untyped_List (I).PAddr;
               NB : constant Word := Word (BI.all.Untyped_List (I).Size_Bits);
               Sz : constant Word := Shift_Left (Word (1), Natural (NB));
            begin
               if P <= Lapic_Phys and then Lapic_Phys < P + Sz then
                  Dev_UT    := BI.all.Untyped_Start + Word (I - 1);
                  Rem_Start := P;
                  exit;
               end if;
            end;
         end if;
      end loop;
      if Dev_UT = 0 then
         Put_String ("[LAPIC] no device-untyped" & ASCII.CR & ASCII.LF);
         return 1;
      end if;
      Off_Frames := (Lapic_Phys - Rem_Start) / 16#1000#;
      while Created < Off_Frames + 1 loop
         declare
            Chunk : constant Word := Word'Min (256, Off_Frames + 1 - Created);
         begin
            R := Retype_Object (Dev_UT, Object_Frame, 12, CNode_Slot, 0, Slot, Chunk);
            if R /= 0 then
               Put_String ("[LAPIC] retype FAIL "); Put_Hex (R);
               Put_String (ASCII.CR & ASCII.LF);
               return 2;
            end if;
            Created := Created + Chunk;
            Slot    := Slot + Chunk;
         end;
      end loop;
      R := Page_Map (Lapic_Frame_Slot + Off_Frames, Get_Root_VSpace, Lapic_VAddr);
      if R /= 0 then
         Put_String ("[LAPIC] map FAIL "); Put_Hex (R);
         Put_String (ASCII.CR & ASCII.LF);
         return 3;
      end if;
      return 0;
   end Map_Lapic;


   -- C9: measure cycles/us via the HPET main counter (10 ms busy-wait).
   procedure Calibrate_Cycles_Per_Us (Cpu_Us : out Word) is
      function MMIO_Read32 (Addr : Word) return Word
        with Import, Convention => C, External_Name => "schild_mmio_read32",
             Global => null;
      procedure MMIO_Write32 (Addr : Word; Val : Word)
        with Import, Convention => C, External_Name => "schild_mmio_write32",
             Global => null;
      function MMIO_Read64 (Addr : Word) return Word
        with Import, Convention => C, External_Name => "schild_mmio_read64",
             Global => null;
      function TSC return Word
        with Import, Convention => C, External_Name => "schild_rdtsc",
             Global => null;
      procedure Pause
        with Import, Convention => C, External_Name => "schild_pause",
             Global => null;

      Hpet_VAddr : constant Word := 16#4C2000#;
      Period_Fs   : Word;
      Freq_Hz     : Word;
      Target      : Word;
      T0_H, T1_H  : Word;
      T0_T, T1_T  : Word;
      Delta_H     : Word;
      Delta_T     : Word;
      Us_Elapsed  : Word;
   begin
      Period_Fs := MMIO_Read32 (Hpet_VAddr + 16#04#);
      if Period_Fs = 0 or Period_Fs = 16#FFFF_FFFF# then
         Put_String ("[C9] HPET period invalid -> fallback 2500" & ASCII.CR & ASCII.LF);
         Cpu_Us := 2500; return;
      end if;
      Freq_Hz := 1_000_000_000_000_000 / Period_Fs;
      Target := Freq_Hz / 100;   -- 10 ms worth of ticks
      if Target = 0 then
         Cpu_Us := 2500; return;
      end if;

      Put_String ("[C9] HPET period_fs="); Put_Dec (Period_Fs);
      Put_String (" freq_hz="); Put_Dec (Freq_Hz);
      Put_String (ASCII.CR & ASCII.LF);

      T0_H := MMIO_Read64 (Hpet_VAddr + 16#F0#);
      T0_T := TSC;
      MMIO_Write32 (Hpet_VAddr + 16#10#, 1);  -- ENABLE_CNF: start the main counter
      declare
         Iter : Natural := 0;
      begin
         loop
            T1_H := MMIO_Read64 (Hpet_VAddr + 16#F0#);
            exit when T1_H - T0_H >= Target;
            Pause;
            Iter := Iter + 1;
            exit when Iter >= 10_000_000;
         end loop;
         if Iter >= 10_000_000 then
            Put_String ("[C9] HPET wait timeout -> fallback 2500" & ASCII.CR & ASCII.LF);
            Cpu_Us := 2500; return;
         end if;
      end;
      T1_T := TSC;

      Delta_H := T1_H - T0_H;
      Delta_T := T1_T - T0_T;
      Us_Elapsed := Delta_H * 1_000_000 / Freq_Hz;  -- microseconds
      if Us_Elapsed = 0 then
         Cpu_Us := 2500; return;
      end if;
      Cpu_Us := Delta_T / Us_Elapsed;

      if Cpu_Us < 500 or Cpu_Us > 10_000 then
         Put_String ("[C9] HPET cycles/us out of range -> fallback 2500" & ASCII.CR & ASCII.LF);
         Cpu_Us := 2500;
      end if;
      Cycles_Per_Us_Stored := Cpu_Us;
   end Calibrate_Cycles_Per_Us;

    -- MLS address helpers (from C)
    function MLS_Entry_Addr return Word
      with Import, Convention => C, External_Name => "schild_mls_entry_addr";
    function MLS_Stack_Addr return Word
      with Import, Convention => C, External_Name => "schild_mls_stack_addr";

    -- Config Daemon address helpers (from C)
    function Config_Entry_Addr return Word
      with Import, Convention => C, External_Name => "schild_config_entry_addr";
    function Config_Stack_Addr return Word
      with Import, Convention => C, External_Name => "schild_config_stack_addr";

    function Launch_MLS_Server return Word is
       BI : constant BI_Access := Get_BootInfo;
       Min_Size_Bits : constant Word := 20;  -- 1MB (skip tiny RAM chunks)
       UT1, UT2, UT3, UT4, UT5, UT6 : Cap_Ref := 0;
       Found    : Natural := 0;
       VSpace_Slot : constant Cap_Ref := Get_Root_VSpace;
       EP_Slot     : constant Cap_Ref := MLS_EP_Slot;
       TCB_Slot    : constant Cap_Ref := MLS_TCB_Slot;
       Fault_Slot  : constant Cap_Ref := MLS_Fault_Slot;
       IPC_Frame_Slot : constant Cap_Ref := MLS_IPC_Frame_Slot;
       SC_Slot     : constant Cap_Ref := MLS_SC_Slot;   -- MCS scheduling context
       Reply_Slot  : constant Cap_Ref := MLS_Reply_Slot;   -- MCS reply object
       IPC_Buf_VAddr  : constant Word := 16#500000#;
       -- H112: own CSpace (CNode) + minted-cap CPtrs (encoded: index << 60).
       MLS_CSpace_Bits  : constant Word := 4;    -- 16 slots
       Root_CNode_Depth : constant Word := 64;
       MLS_EP_Cn        : constant Word := 1;
       MLS_Ping_Ntfn_Cn : constant Word := 2;
       MLS_Reply_Cn     : constant Word := 3;
       MLS_EP_CPtr      : constant Word := 16#1000_0000_0000_0000#;  -- 1 << 60
       MLS_Reply_CPtr   : constant Word := 16#3000_0000_0000_0000#;  -- 3 << 60
       R : Word;
       Load_Status, Load_Entry : Word := 0;
       function Mls_Daemon_Elf_Start return Word
         with Import, Convention => C, External_Name => "schild_mls_daemon_elf_start";
       function Mls_Daemon_Elf_Size return Word
         with Import, Convention => C, External_Name => "schild_mls_daemon_elf_size";
    begin
       -- UT1..UT4: all MUST be RAM (non-device) untyped — kernel objects (TCB,
       -- endpoint, notification) and the IPC buffer frame cannot be retyped
       -- from device memory (device-bypass removed, P0-2).
       for I in 1 .. N_UNTYPED loop
          exit when Found >= 6;
          if BI.all.Untyped_List (I).Size_Bits > 0
            and then Word (BI.all.Untyped_List (I).Size_Bits) >= Min_Size_Bits
            and then BI.all.Untyped_List (I).PAddr >= 16#800000#
             and then BI.all.Untyped_List (I).PAddr <  16#20000000#
            and then BI.all.Untyped_List (I).Is_Device = 0
          then
             if UT1 = 0 then
                UT1 := BI.all.Untyped_Start + Word (I - 1);
                Found := Found + 1;
             elsif UT2 = 0 then
                UT2 := BI.all.Untyped_Start + Word (I - 1);
                Found := Found + 1;
             elsif UT3 = 0 then
                UT3 := BI.all.Untyped_Start + Word (I - 1);
                Found := Found + 1;
             elsif UT4 = 0 then
                -- Dedicated IPC buffer frame (RAM).
                UT4 := BI.all.Untyped_Start + Word (I - 1);
                Found := Found + 1;
             elsif UT5 = 0 then
                -- MCS scheduling context (RAM).
                UT5 := BI.all.Untyped_Start + Word (I - 1);
                Found := Found + 1;
             elsif UT6 = 0 then
                -- MCS reply object (RAM).
                UT6 := BI.all.Untyped_Start + Word (I - 1);
                Found := Found + 1;
             end if;
          end if;
       end loop;

       if Found < 6 then
          Put_String ("[S7.7] FATAL: Need 6 RAM untyped, found ");
          Put_Dec (Word (Found));
          Put_String (ASCII.CR & ASCII.LF);
          return 1;
       end if;


       -- 1. Endpoint at slot MLS_EP_Slot (4096)
       Put_String ("[S7.7] Endpoint at 4096... ");
       R := Retype_Object (UT1, Object_Endpoint, 0, CNode_Slot, 0, EP_Slot, 1);
       Put_Hex (R); Put_String (ASCII.CR & ASCII.LF);

   --  H88: badged copy of MLS endpoint in root CSpace (badge=Role_Root*256+Level_Root=4, R2 root).
   Put_String ("[H88] Mint badged MLS_EP @4176... ");
   R := CNode_Mint (CNode_Slot, Root_MLS_EP_Badged_Slot, 64,
                    CNode_Slot, EP_Slot, 64, 16#F#,
                    Role_Root * 256 + Level_Root);
   Put_Hex (R); Put_String (ASCII.CR & ASCII.LF);
   if R /= 0 then return 2; end if;

       -- 2. Fault endpoint at slot MLS_Fault_Slot (fault handler MUST be an endpoint)
       Put_String ("[S7.7] FaultEP at 4097... ");
       R := Retype_Object (UT2, Object_Endpoint, 0, CNode_Slot, 0, Fault_Slot, 1);
       Put_Hex (R); Put_String (ASCII.CR & ASCII.LF);

       -- 3. TCB at slot 200
       Put_String ("[S7.7] TCB at 4098... ");
       R := Retype_Object (UT3, Object_TCB, 0, CNode_Slot, 0, TCB_Slot, 1);
       Put_Hex (R); Put_String (ASCII.CR & ASCII.LF);

       -- 4. Dedicated 4K IPC buffer frame (RAM) at slot 202
       Put_String ("[S7.7] IPC frame at 4099... ");
       R := Retype_Object (UT4, Object_Frame, 0, CNode_Slot, 0, IPC_Frame_Slot, 1);
       Put_Hex (R); Put_String (ASCII.CR & ASCII.LF);

       -- 4.5 H87 Stage 2: MLS_PML4 + page tables + Load_Elf (Phase B).
       -- 4 page tables (PML4/PDPT/PD/PT_Lo), all retyped from UT4 (already
       -- holds IPC and shared frames; UT4 is a >=1MB RAM untyped, capacity
       -- ~14 x 4K left). Image (0x400000), IPC buf (0x500000) and shared
       -- frame (0x540000) are all in one 2 MB range, so PT_Lo at 0x400000
       -- covers all three (FS pattern: PT_Lo @0x400000, IPC @0x530000).
       -- A separate UT (7th scan) starved Launch_FS_Daemon in Stage 1.
       Put_String ("[H87s2] retype MLS_PML4@4181... ");
       R := Retype_Object (UT4, Object_PML4, 0, CNode_Slot, 0, MLS_PML4_Slot, 1);
       Put_Hex (R); Put_String (ASCII.CR & ASCII.LF); if R /= 0 then return 2; end if;
       Put_String ("[H87s2] retype MLS_PDPT@4182... ");
       R := Retype_Object (UT4, Object_PDPT, 0, CNode_Slot, 0, MLS_PDPT_Slot, 1);
       Put_Hex (R); Put_String (ASCII.CR & ASCII.LF); if R /= 0 then return 2; end if;
       Put_String ("[H87s2] retype MLS_PD@4183... ");
       R := Retype_Object (UT4, Object_PageDirectory, 0, CNode_Slot, 0, MLS_PD_Slot, 1);
       Put_Hex (R); Put_String (ASCII.CR & ASCII.LF); if R /= 0 then return 2; end if;
       Put_String ("[H87s2] retype MLS_PT_Lo@4184... ");
       R := Retype_Object (UT4, Object_PageTable, 0, CNode_Slot, 0, MLS_PT_Lo_Slot, 1);
       Put_Hex (R); Put_String (ASCII.CR & ASCII.LF); if R /= 0 then return 2; end if;
       R := ASID_Pool_Assign (6, MLS_PML4_Slot);
       if R /= 0 then Put_String ("[H87s2] ASID assign FAIL" & ASCII.CR & ASCII.LF); return 2; end if;
       R := PDPT_Map (MLS_PDPT_Slot, MLS_PML4_Slot, 0);
       if R /= 0 then Put_String ("[H87s2] PDPTMap FAIL" & ASCII.CR & ASCII.LF); return 2; end if;
       R := Page_Directory_Map (MLS_PD_Slot, MLS_PML4_Slot, 0);
       if R /= 0 then Put_String ("[H87s2] PDMap FAIL" & ASCII.CR & ASCII.LF); return 2; end if;
       R := Page_Table_Map (MLS_PT_Lo_Slot, MLS_PML4_Slot, 16#400000#);
       if R /= 0 then Put_String ("[H87s2] PTLoMap FAIL" & ASCII.CR & ASCII.LF); return 2; end if;
       declare
          Root_VSpace : constant Cap_Ref := Get_Root_VSpace;
       begin
          Load_Elf (Mls_Daemon_Elf_Start, Mls_Daemon_Elf_Size,
                    MLS_PML4_Slot, Root_VSpace, UT4, CNode_Slot,
                    MLS_Image_Frame_Base, 64, Load_Status, Load_Entry);
          if Load_Status /= 0 then
             Put_String ("[H87s2] Load_Elf FAIL" & ASCII.CR & ASCII.LF);
             return 2;
          end if;
       end;
       Put_String ("[H87s2] Load_Elf OK entry=0x"); Put_Hex (Load_Entry); Put_String (ASCII.CR & ASCII.LF);

       -- 5. Map the IPC frame into the MLS VSpace at 0x500000
       Put_String ("[S7.7] PageMap 0x500000... ");
       R := Page_Map (IPC_Frame_Slot, MLS_PML4_Slot, IPC_Buf_VAddr);
       Put_Hex (R); Put_String (ASCII.CR & ASCII.LF);

       -- 5.1 H87 Stage 1: MLS shared frame @0x540000 for ep/reply. Retype a
       -- second 4K from UT4 (already used for the IPC frame; UT4 is a >=1MB
       -- RAM untyped, seL4 allows multiple retypes from one UT — same pattern
       -- as FS page tables from UT_CN). A new untyped starved Launch_FS_Daemon
       -- (NVMe I/O CQ FAILED in the first Stage 1 attempt).
       Put_String ("[H87s1] Retype MLS shared frame@4180... ");
       R := Retype_Object (UT4, Object_Frame, 0, CNode_Slot, 0, MLS_Shared_Frame_Slot, 1);
       Put_Hex (R); Put_String (ASCII.CR & ASCII.LF);
       if R /= 0 then return 2; end if;
       R := Page_Map (MLS_Shared_Frame_Slot, MLS_PML4_Slot, 16#540000#);
       if R /= 0 then Put_String ("[H87s1] PageMap 0x540000 FAIL" & ASCII.CR & ASCII.LF); return 2; end if;
       --  H87s1 fix: frame cap maps once per cap (FS round 42 pattern).
       --  Mint a copy @4150 and map it into the root VSpace, because
       --  schild_mls_shared_write() writes 0x540000 from the root task
       --  before TCB_Resume.  VSpace_Slot (=3) is CapInitThreadVSpace.
       Put_String ("[H87s1] Mint MLS shared frame copy@4150... ");
       R := CNode_Mint (CNode_Slot, MLS_Shared_Frame_Copy_Slot, 64,
                        CNode_Slot, MLS_Shared_Frame_Slot, 64, 16#F#, 0);
       Put_Hex (R); Put_String (ASCII.CR & ASCII.LF);
       if R /= 0 then return 2; end if;
       R := Page_Map (MLS_Shared_Frame_Copy_Slot, VSpace_Slot, 16#540000#);
       if R /= 0 then Put_String ("[H87s1] PageMap root 0x540000 FAIL" & ASCII.CR & ASCII.LF); return 2; end if;
       Put_String ("[H87s1] PageMap root 0x540000 OK" & ASCII.CR & ASCII.LF);

       -- 5.5 MCS: scheduling context + reply object, configure + bind.
       R := Setup_MCS_Thread (BI.all.SchedControl_Start, UT5, UT6,
                              SC_Slot, Reply_Slot, TCB_Slot,
                              MLS_Budget_Us, MLS_Period_Us, MLS_SC_Badge);
       Put_Hex (R); Put_String (ASCII.CR & ASCII.LF);

       -- 6. SetSpace (fault handler + cspace/vspace)
       -- H112: own CSpace (CNode) + minimal minted caps, so a compromised
       -- MLS daemon cannot Signal the root's IRQ_Ntfn/Timeout_EP/Root_Fault_EP.
       Put_String ("[H112] MLS CNode@4128... ");
       R := Retype_Object (UT4, Object_CNode, MLS_CSpace_Bits, CNode_Slot, 0, MLS_CSpace_Slot, 1);
       Put_Hex (R); Put_String (ASCII.CR & ASCII.LF);
       if R /= 0 then return 2; end if;
       R := CNode_Mint (MLS_CSpace_Slot, MLS_EP_Cn, MLS_CSpace_Bits,
                        CNode_Slot, EP_Slot, Root_CNode_Depth, 16#F#, 0);
       if R /= 0 then Put_String ("[H112] mint ep FAIL" & ASCII.CR & ASCII.LF); return 2; end if;
       R := CNode_Mint (MLS_CSpace_Slot, MLS_Reply_Cn, MLS_CSpace_Bits,
                        CNode_Slot, Reply_Slot, Root_CNode_Depth, 16#F#, 0);
       if R /= 0 then Put_String ("[H112] mint reply FAIL" & ASCII.CR & ASCII.LF); return 2; end if;
       R := CNode_Mint (MLS_CSpace_Slot, MLS_Ping_Ntfn_Cn, MLS_CSpace_Bits,
                        CNode_Slot, MLS_Ping_Ntfn_Slot, Root_CNode_Depth, 16#F#, 1);
       if R /= 0 then Put_String ("[H112] mint ping FAIL" & ASCII.CR & ASCII.LF); return 2; end if;
       Put_String ("[S7.7] SetSpace... ");
       -- H112: own CSpace (the fault EP stays the plain root CPtr 4097 — a
       -- dedicated fault endpoint needs no badge, unlike NetServer's shared one).
       R := TCB_Set_Fault_Handler (TCB_Slot, Fault_Slot,
                                    MLS_CSpace_Slot, 0, MLS_PML4_Slot, 0);
       Put_Hex (R); Put_String (ASCII.CR & ASCII.LF);

       -- 7. SetIPCBuffer: dedicate the 4K frame at 0x500000 to the MLS TCB
       Put_String ("[S7.7] SetIPCBuffer... ");
       R := TCB_Set_IPC_Buffer (TCB_Slot, IPC_Frame_Slot, IPC_Buf_VAddr);
       Put_Hex (R); Put_String (ASCII.CR & ASCII.LF);

       -- 8. Write registers (RIP + RSP)
       Put_String ("[S7.7] WriteRegs... ");
       R := TCB_Write_Registers (TCB_Slot, Load_Entry, 16#404018#);  -- stack top in mls_daemon.elf
       Put_Hex (R); Put_String (ASCII.CR & ASCII.LF);

       -- 9. H87 Stage 1: write ep/reply into the MLS shared frame @0x540000.
       declare
          procedure Set_MLS_IPC (Addr : Word)
            with Import, Convention => C, External_Name => "schild_set_mls_ipc_buf";
          procedure C_MLS_Shared_Write (EP, Reply : Word)
            with Import, Convention => C, External_Name => "schild_mls_shared_write";
       begin
          Set_MLS_IPC (IPC_Buf_VAddr);
          -- H112: the daemon uses its own-CSpace CPtrs (encoded: 1<<60, 3<<60).
          C_MLS_Shared_Write (MLS_EP_CPtr, MLS_Reply_CPtr);
       end;

       -- 10. Resume MLS thread
       Put_String ("[S7.7] Resume... ");
       R := TCB_Resume (TCB_Slot);
       Put_Hex (R); Put_String (ASCII.CR & ASCII.LF);

       -- Health Monitoring: remember MLS TCB/entry/stack for restart.
       MLS_TCB_Cap := TCB_Slot;
       MLS_Entry    := Load_Entry;
       MLS_Stack    := 16#404018#;

       -- 11. Yield CPU to let MLS server start its Recv loop
       Yield;

       -- 12. IPC test: Call (send + wait for reply) — end-to-end IPC.
       --    MLS server receives op/level via MR registers, replies via MR[0].
       Put_String ("[S7.7] IPC Call... ");
       R := Call_IPC (EP_Slot, 2, 5);   -- op=2 (same-level), target_level=5
       Put_Hex (R); Put_String (ASCII.CR & ASCII.LF);
       Put_String ("[S7.7] Reply MR0 (result): ");
       Put_Hex (Read_IPC_MR0); Put_String (ASCII.CR & ASCII.LF);

       -- R3: exercise all three Bell-LaPadula ops via IPC (badge=0 => Public).
       R := Call_IPC (EP_Slot, 0, 0);   -- read-down: Public >= Public  -> 1
       Put_String ("[R3] MLS op=0 read-down reply (expect 1): ");
       Put_Hex (Read_IPC_MR0); Put_String (ASCII.CR & ASCII.LF);
       R := Call_IPC (EP_Slot, 1, 4);   -- write-up: Public(0) <= Top_Secret(4) -> 1
       Put_String ("[R3] MLS op=1 write-up reply (expect 1): ");
       Put_Hex (Read_IPC_MR0); Put_String (ASCII.CR & ASCII.LF);
       R := Call_IPC (EP_Slot, 2, 4);   -- equal: Public(0) != Top_Secret(4) -> 0
       Put_String ("[R3] MLS op=2 equal reply (expect 0): ");
       Put_Hex (Read_IPC_MR0); Put_String (ASCII.CR & ASCII.LF);

       Put_String ("[S7.7] MLS Server launched successfully" & ASCII.CR & ASCII.LF);
       Schild_HM_Model.Launch (HM_St, Schild_HM_Model.HM_MLS);
       Schild_Launch_Model.Launch (Launch_St, Schild_Launch_Model.MLS, Natural (Fault_Slot));
       return 0;
    end Launch_MLS_Server;

    -- ==========================================================================
    -- R3: isolated Config Daemon process (own fault domain).
    --   Retype an endpoint @4119, fault endpoint @4120, TCB @4121 and a
    --   dedicated IPC buffer frame @4122 (mapped @0x52B000), then resume the
    --   config_daemon_main thread.  Returns 0 on success.
    -- ==========================================================================
    function Launch_Config_Daemon return Word is
       BI : constant BI_Access := Get_BootInfo;
       Min_Size_Bits : constant Word := 20;  -- 1MB (skip tiny RAM chunks)
       UT1, UT2, UT3, UT4, UT5, UT6 : Cap_Ref := 0;
       Found : Natural := 0;
       VSpace_Slot : constant Cap_Ref := Get_Root_VSpace;
       EP_Slot     : constant Cap_Ref := Config_EP_Slot;
       TCB_Slot    : constant Cap_Ref := Config_TCB_Slot;
       Fault_Slot  : constant Cap_Ref := Config_Fault_Slot;
       IPC_Frame_Slot : constant Cap_Ref := Config_IPC_Frame_Slot;
       SC_Slot     : constant Cap_Ref := Config_SC_Slot;
       Reply_Slot  : constant Cap_Ref := Config_Reply_Slot;
       IPC_Buf_VAddr  : constant Word := 16#52B000#;
       -- H112: own CSpace (CNode) + minted-cap CPtrs (encoded: index << 60).
       Config_CSpace_Bits  : constant Word := 4;
       Root_CNode_Depth : constant Word := 64;
       Config_EP_Cn        : constant Word := 1;
       Config_Ping_Ntfn_Cn : constant Word := 2;
       Config_Reply_Cn     : constant Word := 3;
       Config_EP_CPtr      : constant Word := 16#1000_0000_0000_0000#;  -- 1 << 60
       Config_Reply_CPtr   : constant Word := 16#3000_0000_0000_0000#;  -- 3 << 60
       R : Word;
       Load_Status, Load_Entry : Word := 0;
       function Config_Daemon_Elf_Start return Word
         with Import, Convention => C, External_Name => "schild_config_daemon_elf_start";
       function Config_Daemon_Elf_Size return Word
         with Import, Convention => C, External_Name => "schild_config_daemon_elf_size";
    begin
       for I in 1 .. N_UNTYPED loop
          exit when Found >= 6;
          if BI.all.Untyped_List (I).Size_Bits > 0
            and then Word (BI.all.Untyped_List (I).Size_Bits) >= Min_Size_Bits
            and then BI.all.Untyped_List (I).PAddr >= 16#800000#
            and then BI.all.Untyped_List (I).PAddr <  16#20000000#
            and then BI.all.Untyped_List (I).Is_Device = 0
          then
             if UT1 = 0 then
                UT1 := BI.all.Untyped_Start + Word (I - 1); Found := Found + 1;
             elsif UT2 = 0 then
                UT2 := BI.all.Untyped_Start + Word (I - 1); Found := Found + 1;
             elsif UT3 = 0 then
                UT3 := BI.all.Untyped_Start + Word (I - 1); Found := Found + 1;
             elsif UT4 = 0 then
                UT4 := BI.all.Untyped_Start + Word (I - 1); Found := Found + 1;
             elsif UT5 = 0 then
                UT5 := BI.all.Untyped_Start + Word (I - 1); Found := Found + 1;
             elsif UT6 = 0 then
                UT6 := BI.all.Untyped_Start + Word (I - 1); Found := Found + 1;
             end if;
          end if;
       end loop;
       if Found < 6 then
          Put_String ("[R3] FATAL: need 6 RAM untyped for Config Daemon" & ASCII.CR & ASCII.LF);
          return 1;
       end if;
       R := Retype_Object (UT1, Object_Endpoint, 0, CNode_Slot, 0, EP_Slot, 1);
       if R /= 0 then return 2; end if;

   --  H88: badged copy of Config endpoint in root CSpace (badge=Role_Root*256+Level_Root=4, R2 root).
   Put_String ("[H88] Mint badged Config_EP @4178... ");
   R := CNode_Mint (CNode_Slot, Root_Config_EP_Badged_Slot, 64,
                    CNode_Slot, EP_Slot, 64, 16#F#,
                    Role_Root * 256 + Level_Root);
   Put_Hex (R); Put_String (ASCII.CR & ASCII.LF);
   if R /= 0 then return 2; end if;
       R := Retype_Object (UT2, Object_Endpoint, 0, CNode_Slot, 0, Fault_Slot, 1);
       if R /= 0 then return 3; end if;
       R := Retype_Object (UT3, Object_TCB, 0, CNode_Slot, 0, TCB_Slot, 1);
       if R /= 0 then return 4; end if;
       R := Retype_Object (UT4, Object_Frame, 0, CNode_Slot, 0, IPC_Frame_Slot, 1);
       if R /= 0 then return 5; end if;
       R := Page_Map (IPC_Frame_Slot, VSpace_Slot, IPC_Buf_VAddr);
       if R /= 0 then return 6; end if;

       --  H87 Stage 2: Config_PML4 + page tables + Load_Elf (from UT4, like MLS).
       R := Retype_Object (UT4, Object_PML4, 0, CNode_Slot, 0, Config_PML4_Slot, 1);
       if R /= 0 then return 2; end if;
       R := Retype_Object (UT4, Object_PDPT, 0, CNode_Slot, 0, Config_PDPT_Slot, 1);
       if R /= 0 then return 2; end if;
       R := Retype_Object (UT4, Object_PageDirectory, 0, CNode_Slot, 0, Config_PD_Slot, 1);
       if R /= 0 then return 2; end if;
       R := Retype_Object (UT4, Object_PageTable, 0, CNode_Slot, 0, Config_PT_Lo_Slot, 1);
       if R /= 0 then return 2; end if;
       R := ASID_Pool_Assign (6, Config_PML4_Slot);
       if R /= 0 then return 2; end if;
       R := PDPT_Map (Config_PDPT_Slot, Config_PML4_Slot, 0);
       if R /= 0 then return 2; end if;
       R := Page_Directory_Map (Config_PD_Slot, Config_PML4_Slot, 0);
       if R /= 0 then return 2; end if;
       R := Page_Table_Map (Config_PT_Lo_Slot, Config_PML4_Slot, 16#400000#);
       if R /= 0 then return 2; end if;
       declare
          Root_VSpace : constant Cap_Ref := Get_Root_VSpace;
       begin
          Load_Elf (Config_Daemon_Elf_Start, Config_Daemon_Elf_Size,
                    Config_PML4_Slot, Root_VSpace, UT4, CNode_Slot,
                    Config_Image_Frame_Base, 64, Load_Status, Load_Entry);
          if Load_Status /= 0 then
             Put_String ("[H87c] Load_Elf FAIL" & ASCII.CR & ASCII.LF);
             return 2;
          end if;
       end;
       Put_String ("[H87c] Load_Elf OK entry=0x"); Put_Hex (Load_Entry); Put_String (ASCII.CR & ASCII.LF);

       --  H87 Stage 1: Config shared frame @0x550000 (retype from UT4 + mint copy).
       R := Retype_Object (UT4, Object_Frame, 0, CNode_Slot, 0, Config_Shared_Frame_Slot, 1);
       if R /= 0 then return 2; end if;
       R := Page_Map (Config_Shared_Frame_Slot, Config_PML4_Slot, 16#550000#);
       if R /= 0 then return 2; end if;
       R := CNode_Mint (CNode_Slot, Config_Shared_Frame_Copy_Slot, 64,
                        CNode_Slot, Config_Shared_Frame_Slot, 64, 16#F#, 0);
       if R /= 0 then return 2; end if;
       R := Page_Map (Config_Shared_Frame_Copy_Slot, VSpace_Slot, 16#550000#);
       if R /= 0 then return 2; end if;

       -- MCS: scheduling context + reply object, configure + bind.
       R := Setup_MCS_Thread (BI.all.SchedControl_Start, UT5, UT6,
                              SC_Slot, Reply_Slot, TCB_Slot,
                              Config_Budget_Us, Config_Period_Us, Config_SC_Badge);
       if R /= 0 then return 11; end if;
       -- H112: own CSpace (CNode) + minimal minted caps for the Config daemon.
       Put_String ("[H112] Config CNode@4129... ");
       R := Retype_Object (UT4, Object_CNode, Config_CSpace_Bits, CNode_Slot, 0, Config_CSpace_Slot, 1);
       Put_Hex (R); Put_String (ASCII.CR & ASCII.LF);
       if R /= 0 then
          --  Fail closed: a null Config CNode later surfaces as a confusing
          --  "invoke null cap #4129" in the R15 mint.  Catch the untyped
          --  exhaustion here, at the call site.
          Put_String ("[H112] Config CNode retype FAIL (untyped exhausted?)" & ASCII.CR & ASCII.LF);
          loop null; end loop;
       end if;
       R := CNode_Mint (Config_CSpace_Slot, Config_EP_Cn, Config_CSpace_Bits,
                        CNode_Slot, EP_Slot, Root_CNode_Depth, 16#F#, 0);
       if R /= 0 then Put_String ("[H112] mint config ep FAIL" & ASCII.CR & ASCII.LF); return 2; end if;
       R := CNode_Mint (Config_CSpace_Slot, Config_Reply_Cn, Config_CSpace_Bits,
                        CNode_Slot, Reply_Slot, Root_CNode_Depth, 16#F#, 0);
       if R /= 0 then Put_String ("[H112] mint config reply FAIL" & ASCII.CR & ASCII.LF); return 2; end if;
       R := CNode_Mint (Config_CSpace_Slot, Config_Ping_Ntfn_Cn, Config_CSpace_Bits,
                        CNode_Slot, Config_Ping_Ntfn_Slot, Root_CNode_Depth, 16#F#, 1);
       if R /= 0 then Put_String ("[H112] mint config ping FAIL" & ASCII.CR & ASCII.LF); return 2; end if;
       R := TCB_Set_Fault_Handler (TCB_Slot, Fault_Slot,
                                   Config_CSpace_Slot, 0, Config_PML4_Slot, 0);
       if R /= 0 then return 7; end if;
       R := TCB_Set_IPC_Buffer (TCB_Slot, IPC_Frame_Slot, IPC_Buf_VAddr);
       if R /= 0 then return 8; end if;
       R := TCB_Write_Registers (TCB_Slot, Load_Entry, 16#404018#);
       if R /= 0 then return 9; end if;
       declare
          procedure C_Config_Shared_Write (EP, Reply : Word)
            with Import, Convention => C, External_Name => "schild_config_shared_write";
       begin
          -- H112: the daemon uses its own-CSpace CPtrs (encoded: 1<<60, 3<<60).
          C_Config_Shared_Write (Config_EP_CPtr, Config_Reply_CPtr);
       end;
       R := TCB_Resume (TCB_Slot);
       if R /= 0 then return 10; end if;

       -- Health Monitoring: remember Config Daemon TCB/entry/stack for restart.
       Cfg_TCB_Cap := TCB_Slot;
       Cfg_Entry    := Load_Entry;
       Cfg_Stack    := 16#404018#;

       Yield;
       -- IPC test: validate at Top_Secret (level=4) -> expect reply 1.
       R := Call_IPC (EP_Slot, 0, 4);
       Put_String ("[R3] Config Daemon validate@Top_Secret reply (expect 1): ");
       Put_Hex (Read_IPC_MR0);
       Put_String (ASCII.CR & ASCII.LF);
       -- Deny path: validate at Public (level=0) -> expect reply 0.
       R := Call_IPC (EP_Slot, 0, 0);
       Put_String ("[R3] Config Daemon validate@Public reply (expect 0): ");
       Put_Hex (Read_IPC_MR0);
       Put_String (ASCII.CR & ASCII.LF);
       Put_String ("[R3] Config Daemon launched successfully" & ASCII.CR & ASCII.LF);
       Schild_HM_Model.Launch (HM_St, Schild_HM_Model.HM_Config_Daemon);
       Schild_Launch_Model.Launch
         (Launch_St, Schild_Launch_Model.Config_Daemon, Natural (Fault_Slot));
       return 0;
    end Launch_Config_Daemon;

   -- ==========================================================================
   -- W2: real NIC discovery (ECAM + MSI) for the seL4 NetServer.
   --
   -- The root task maps a 2 MiB large frame covering the ECAM (MMCONFIG) window
   -- (0xF0000000, buses 0..1) into its own VSpace, scans bus 0 config space for
   -- the e1000/e1000e NIC, reads BAR0 and programs MSI.  On QEMU i440FX (no
   -- MMCONFIG) the ECAM scan finds nothing, so it falls back to a legacy
   -- port-I/O PCI scan (0xCF8/0xCFC) that reads the real BAR0 (0xfebc0000 on
   -- SeaBIOS) instead of a hardcoded address.
   -- ==========================================================================
   Nic_BAR0    : Word := 0;
   Nic_Bus     : Word := 0;
   Nic_Dev     : Word := 0;
   Nic_Func    : Word := 0;
   Nic_Is_Real : Boolean := False;

   -- W7: NVMe storage discovery (ECAM) for the seL4 NetServer.
   Nvme_BAR0   : Word := 0;
   -- H87: physical base of the netserver.elf image (for its own DMA offset).
   Net_Image_Phys : Word := 0;

   function Get_Net_DMA_Phys return Word is
   begin
      return Net_DMA_Phys;
   end Get_Net_DMA_Phys;

   -- H86: what is left of the NIC device-untyped once the NIC frames are
   -- retyped.  The FS daemon maps its NVMe frames from the same capability,
   -- so the root task has to remember where the free region starts.
   Nic_UT_Cap       : Cap_Ref := 0;
   Nic_UT_PAddr     : Word := 0;
   Nic_UT_Bits      : Word := 0;
   Nic_UT_Rem_Start : Word := 0;

   -- T580: the NVMe BAR0 frames were retyped early (from the shared NIC/NVMe
   -- device-untyped) into Nvme_Frame_Slot; the FS daemon just maps them.
   Nvme_Frames_Ready : Boolean := False;

   -- H86: first cap slot above the frames the NetServer MMIO window already
   -- consumed.  The device untyped can span hundreds of frames (QEMU i440fx
   -- maps the whole 16 MB PCI window), so the FS NVMe frames cannot use a
   -- fixed slot range below MMIO_Frame_Base.
   Next_Free_Slot : Cap_Ref := 0;

   Ecam_VAddr : constant Word := 16#0080_0000#;  -- root-VSpace vaddr (8 MiB, 2 MiB aligned)

   function MMIO_Read32 (Addr : Word) return Word
     with Import, Convention => C, External_Name => "schild_mmio_read32";
   procedure MMIO_Write32 (Addr, Val : Word)
     with Import, Convention => C, External_Name => "schild_mmio_write32";

   function Ecam_Read (Bus, Dev, Func, Off : Word) return Word is
      A : constant Word := Ecam_VAddr
        + Bus * 16#10_0000# + Dev * 16#8000# + Func * 16#1000# + Off;
   begin
      return MMIO_Read32 (A);
   end Ecam_Read;

   procedure Ecam_Write (Bus, Dev, Func, Off, Val : Word) is
      A : constant Word := Ecam_VAddr
        + Bus * 16#10_0000# + Dev * 16#8000# + Func * 16#1000# + Off;
   begin
      MMIO_Write32 (A, Val);
   end Ecam_Write;

   -- Program the MSI capability so the device delivers interrupts as a memory
   -- write to the LAPIC (0xFEE00000) at `Vector`.  Returns True on success.
   function Program_MSI (Bus, Dev, Func, Vector : Word) return Boolean is
      Cap_Off : Word := Ecam_Read (Bus, Dev, Func, 16#34#) and 16#FF#;
      Hdr     : Word;
   begin
      for I in 1 .. 16 loop
         exit when Cap_Off = 0 or Cap_Off > 16#FC#;
         Hdr := Ecam_Read (Bus, Dev, Func, Cap_Off);
         if (Hdr and 16#FF#) = 16#05# then
            declare
               Ctl      : constant Word := Shift_Right (Hdr, 16) and 16#FFFF#;
               Msi_Addr : constant Word := 16#FEE0_0000# or (C_Get_Apic_Id * 16#1000#);
            begin
               if (Ctl and 16#0080#) /= 0 then
                  Ecam_Write (Bus, Dev, Func, Cap_Off + 4, Msi_Addr);
                  Ecam_Write (Bus, Dev, Func, Cap_Off + 8, 0);
                  Ecam_Write (Bus, Dev, Func, Cap_Off + 12, Vector);
               else
                  Ecam_Write (Bus, Dev, Func, Cap_Off + 4, Msi_Addr);
                  Ecam_Write (Bus, Dev, Func, Cap_Off + 8, Vector);
               end if;
               Ecam_Write (Bus, Dev, Func, Cap_Off, Hdr or 16#0001_0000#);
               --  Set PCI Command Interrupt Disable (bit 10) so the device stops
               --  asserting legacy INTx and actually uses the MSI it was given.
               --  (The I219 otherwise keeps driving INTA#, which seL4 is not
               --  listening to — so no interrupt ever reaches the ntfn.)
               declare
                  Pci_Cmd : Word := Ecam_Read (Bus, Dev, Func, 16#04#);
               begin
                  Ecam_Write (Bus, Dev, Func, 16#04#, Pci_Cmd or 16#0400#);
               end;
               --  Diagnostic: read back the programmed MSI capability so we can
               --  see (a) whether the 64-bit data landed at cap+0x0C vs cap+0x08
               --  and (b) whether MSI Enable + PCI Interrupt Disable stuck.
               Put_String ("[MSI] ctl="); Put_Hex (Ctl);
               Put_String (" off="); Put_Hex (Cap_Off);
               Put_String (" addr="); Put_Hex (Ecam_Read (Bus, Dev, Func, Cap_Off + 4));
               Put_String (" d8="); Put_Hex (Ecam_Read (Bus, Dev, Func, Cap_Off + 8));
               Put_String (" dC="); Put_Hex (Ecam_Read (Bus, Dev, Func, Cap_Off + 12));
               Put_String (" hdr="); Put_Hex (Ecam_Read (Bus, Dev, Func, Cap_Off));
               Put_String (" pci="); Put_Hex (Ecam_Read (Bus, Dev, Func, 16#04#));
               Put_String (ASCII.CR & ASCII.LF);
               return True;
            end;
         end if;
         Cap_Off := Shift_Right (Hdr, 8) and 16#FF#;
      end loop;
      return False;
   end Program_MSI;

   --  Read back + print the I219 MSI capability (late-boot verification, since
   --  Program_MSI's own print runs at Stage 8.3 and scrolls off the framebuffer).
   procedure Dump_Net_Msi is
      Cap_Off : Word := Ecam_Read (Nic_Bus, Nic_Dev, Nic_Func, 16#34#) and 16#FF#;
      Hdr     : Word;
   begin
      if not Nic_Is_Real then
         Put_String ("[MSI] no real NIC (QEMU 82540EM fallback)" & ASCII.CR & ASCII.LF);
         return;
      end if;
      for I in 1 .. 16 loop
         exit when Cap_Off = 0 or Cap_Off > 16#FC#;
         Hdr := Ecam_Read (Nic_Bus, Nic_Dev, Nic_Func, Cap_Off);
         if (Hdr and 16#FF#) = 16#05# then
            Put_String ("[MSI] ctl="); Put_Hex (Shift_Right (Hdr, 16) and 16#FFFF#);
            Put_String (" off="); Put_Hex (Cap_Off);
             Put_String (" addr="); Put_Hex (Ecam_Read (Nic_Bus, Nic_Dev, Nic_Func, Cap_Off + 4));
             Put_String (" apic_id="); Put_Dec (C_Get_Apic_Id);
             Put_String (" d8="); Put_Hex (Ecam_Read (Nic_Bus, Nic_Dev, Nic_Func, Cap_Off + 8));
            Put_String (" dC="); Put_Hex (Ecam_Read (Nic_Bus, Nic_Dev, Nic_Func, Cap_Off + 12));
            Put_String (" hdr="); Put_Hex (Ecam_Read (Nic_Bus, Nic_Dev, Nic_Func, Cap_Off));
            Put_String (" pci="); Put_Hex (Ecam_Read (Nic_Bus, Nic_Dev, Nic_Func, 16#04#));
            --  PCI Status is bits 16..31 of the Command+Status word at 0x04
            --  (bit 19 = Interrupt Status).  Read it aligned, not at 0x06.
            Put_String (" sts="); Put_Hex (Shift_Right (Ecam_Read (Nic_Bus, Nic_Dev, Nic_Func, 16#04#), 16));
            Put_String (ASCII.CR & ASCII.LF);
            return;
         end if;
         Cap_Off := Shift_Right (Hdr, 8) and 16#FF#;
      end loop;
      Put_String ("[MSI] capability 0x05 not found" & ASCII.CR & ASCII.LF);
   end Dump_Net_Msi;

   -- Map the ECAM window (2 x 2 MiB large frames @ 0xF0000000 = bus 0..3) into
   -- the root VSpace. The T580's NVMe sits on bus 3, past the old 2 MiB window.
   function Map_Ecam return Word is
      BI          : constant BI_Access := Get_BootInfo;
      Ecam_Phys   : constant Word := 16#F000_0000#;
      Root_VSpace : constant Cap_Ref := Get_Root_VSpace;
      Dev_UT      : Cap_Ref := 0;
      R           : Word;
   begin
      for I in 1 .. N_UNTYPED loop
         if BI.all.Untyped_List (I).Size_Bits > 0
           and then BI.all.Untyped_List (I).Is_Device = 1
           and then BI.all.Untyped_List (I).Size_Bits < 64
         then
            declare
               P  : constant Word := BI.all.Untyped_List (I).PAddr;
               Sz : constant Word := Shift_Left (Word (1), Natural (BI.all.Untyped_List (I).Size_Bits));
            begin
               if P <= Ecam_Phys and then Ecam_Phys < P + Sz then
                  Dev_UT := BI.all.Untyped_Start + Word (I - 1);
                  exit;
               end if;
            end;
         end if;
      end loop;
      if Dev_UT = 0 then
         Put_String ("[W2] no device-untyped for ECAM" & ASCII.CR & ASCII.LF);
         return 1;
      end if;

      R := Retype_Object (Dev_UT, Object_LargePage, 21, CNode_Slot, 0, Ecam_Frames_Base, 64);
      if R /= 0 then
         Put_String ("[W2] ECAM retype FAIL "); Put_Hex (R); Put_String (ASCII.CR & ASCII.LF);
         return 2;
      end if;

      for I in Word range 0 .. 63 loop
         R := Page_Map (Ecam_Frames_Base + I, Root_VSpace, Ecam_VAddr + I * 16#20_0000#);
         if R /= 0 then
            Put_String ("[W2] ECAM map FAIL "); Put_Hex (R); Put_String (ASCII.CR & ASCII.LF);
            return 3;
         end if;
      end loop;

      Put_String ("[W2] ECAM window mapped @0x"); Put_Hex (Ecam_VAddr);
      Put_String (ASCII.CR & ASCII.LF);
      return 0;
   end Map_Ecam;

   -- Legacy PCI Configuration Space access via port I/O (0xCF8 address /
   -- 0xCFC data), mirroring Schild_Pci_Scanner.Legacy_Read.  Only bus 0 is
   -- reachable, which is where QEMU (i440FX) places the 82540EM (8086:100E).
   function Read_Pci_Config (Bus, Dev, Func, Off : Word) return Word is
      Addr : constant Word := 16#8000_0000# + Bus * 16#1_0000#
        + Dev * 16#800# + Func * 16#100# + (Off and 16#FC#);
   begin
      declare
         R : Word := IOPort_Out32 (PCI_IOPort_Slot, 16#CF8#, Addr);
      begin null; end;
      return IOPort_In32 (PCI_IOPort_Slot, 16#CFC#);
   end Read_Pci_Config;

   procedure Write_Pci_Config (Bus, Dev, Func, Off, Val : Word) is
      Addr : constant Word := 16#8000_0000# + Bus * 16#1_0000#
        + Dev * 16#800# + Func * 16#100# + (Off and 16#FC#);
   begin
      declare
         R : Word := IOPort_Out32 (PCI_IOPort_Slot, 16#CF8#, Addr);
      begin null; end;
      declare
         R : Word := IOPort_Out32 (PCI_IOPort_Slot, 16#CFC#, Val);
      begin null; end;
   end Write_Pci_Config;

   -- Port-I/O PCI scan: the QEMU i440FX fallback when ECAM is unavailable or
   -- finds no NIC.  Issues a temporary IOPort cap for 0xCF8..0xCFF, scans bus 0
   -- for an Intel e1000/e1000e/I219 (8086:100E/10D3/15D8), reads BAR0, enables
   -- bus-mastering, then revokes the cap (fail-closed, like Program_PIT).
   function Port_Io_Discover_NIC return Word is
      IOPort_Control_Slot : constant Cap_Ref := 7;  -- seL4_CapIOPortControl
      R : Word;
   begin
      R := IOPort_Control_Issue (IOPort_Control_Slot, 16#CF8#, 16#CFF#,
                                 CNode_Slot, PCI_IOPort_Slot, 64);
      if R /= 0 then
         Put_String ("[W2] IOPort issue FAIL (PCI cfg ports)" & ASCII.CR & ASCII.LF);
         return 1;
      end if;

      for Dev in Word range 0 .. 31 loop
         for Fn in Word range 0 .. 7 loop
            declare
               D   : constant Word := Read_Pci_Config (0, Dev, Fn, 0);
               Vid : constant Word := D and 16#FFFF#;
               Did : constant Word := Shift_Right (D, 16) and 16#FFFF#;
            begin
               if Vid = 16#FFFF# then
                  exit when Fn = 0;
               elsif Vid = 16#8086# and then (Did = 16#100E# or Did = 16#10D3# or Did = 16#15D8#) then
                  Nic_Bus := 0; Nic_Dev := Dev; Nic_Func := Fn;
                  Nic_BAR0 := Read_Pci_Config (0, Dev, Fn, 16#10#) and 16#FFFF_FFF0#;
                  --  Enable PCI bus-mastering (command bit 2) so the DMA engine
                  --  can reach the descriptor rings in host RAM.
                  declare
                     Cmd : constant Word := Read_Pci_Config (0, Dev, Fn, 16#04#);
                  begin
                     Write_Pci_Config (0, Dev, Fn, 16#04#, Cmd or 16#0004#);
                  end;
                  --  82540EM (100E) has no MSI: INTx -> PIIX3 PIRQ -> GSI 11.
                  --  Nic_Is_Real=False selects the IOAPIC INTx path in
                  --  Init_NetServer_IRQ (GSI 11 matches QEMU slot 00:03.0).
                  Nic_Is_Real := False;
                  Put_String ("[W2] port-I/O NIC found 0x"); Put_Hex (Vid);
                  Put_String (":"); Put_Hex (Did);
                  Put_String (" BAR0=0x"); Put_Hex (Nic_BAR0);
                  Put_String (ASCII.CR & ASCII.LF);
                  R := CNode_Delete (CNode_Slot, PCI_IOPort_Slot, 64);
                  return 0;
               end if;
            end;
         end loop;
      end loop;

      R := CNode_Delete (CNode_Slot, PCI_IOPort_Slot, 64);
      Put_String ("[W2] NIC not found (port-I/O scan)" & ASCII.CR & ASCII.LF);
      return 1;
   end Port_Io_Discover_NIC;

   -- Discover the NIC via ECAM (MMCONFIG); fall back to the port-I/O PCI scan
   -- when ECAM is unavailable or finds nothing.  Returns 0 on success, 1 if no
   -- NIC could be discovered at all (no silent hardcoded fallback).
   function Init_NetServer_NIC return Word is
      R : Word := Map_Ecam;
   begin
      if R = 0 then
         for Slot in Word range 0 .. 31 loop
            for Fn in Word range 0 .. 7 loop
               declare
                  D   : constant Word := Ecam_Read (0, Slot, Fn, 0);
                  Vid : constant Word := D and 16#FFFF#;
                  Did : constant Word := Shift_Right (D, 16) and 16#FFFF#;
               begin
                  if Vid = 16#FFFF# then
                     exit when Fn = 0;
                  elsif Vid = 16#8086# and then (Did = 16#15D8# or Did = 16#10D3# or Did = 16#100E#) then
                     Nic_Bus := 0; Nic_Dev := Slot; Nic_Func := Fn;
                     Nic_BAR0 := Ecam_Read (0, Slot, Fn, 16#10#) and 16#FFFF_FFF0#;
                     Nic_Is_Real := True;
                     declare
                        Cmd : constant Word := Ecam_Read (0, Slot, Fn, 16#04#);
                     begin
                        Ecam_Write (0, Slot, Fn, 16#04#, Cmd or 16#0004#);
                     end;
                     Put_String ("[W2] NIC found 0x"); Put_Hex (Vid);
                     Put_String (":"); Put_Hex (Did);
                     Put_String (" BAR0=0x"); Put_Hex (Nic_BAR0);
                     Put_String (ASCII.CR & ASCII.LF);
                     return 0;
                  end if;
               end;
            end loop;
         end loop;
         Put_String ("[W2] ECAM scan found no NIC; port-I/O fallback" & ASCII.CR & ASCII.LF);
      else
         Put_String ("[W2] ECAM unavailable; port-I/O fallback" & ASCII.CR & ASCII.LF);
      end if;

      return Port_Io_Discover_NIC;
   end Init_NetServer_NIC;

   -- Discover the NVMe controller via ECAM and populate Nvme_BAR0.  The ECAM
   -- window is already mapped by Init_NetServer_NIC (do not re-map it).  On
   -- QEMU i440fx the ECAM reads return device-MMIO garbage (no MMCONFIG), so
   -- the scan finds nothing and we fall back to the fixed QEMU NVMe BAR0.
   function Init_NetServer_NVMe return Word is
   begin
      for Bus in Word range 0 .. 127 loop
         for Slot in Word range 0 .. 31 loop
            for Fn in Word range 0 .. 7 loop
               declare
                  D   : constant Word := Ecam_Read (Bus, Slot, Fn, 0);
                  Vid : constant Word := D and 16#FFFF#;
                  Did : constant Word := Shift_Right (D, 16) and 16#FFFF#;
               begin
                  if Vid = 16#FFFF# then
                     exit when Fn = 0;
                  elsif (Shift_Right (Ecam_Read (Bus, Slot, Fn, 16#08#), 16) and 16#FFFF#) = 16#0108#  -- any NVMe (class 01h/08h)
                    or else (Vid = 16#144D# and then Did = 16#A808#)   -- Samsung SM981 (T580)
                    or else (Vid = 16#1B36# and then Did = 16#0010#)   -- QEMU NVMe
                    or else (Vid = 16#8086# and then Did = 16#5845#)   -- Intel NVMe
                  then
                     Nvme_BAR0 := Ecam_Read (Bus, Slot, Fn, 16#10#) and 16#FFFF_FFF0#;
                     declare
                        Cmd : constant Word := Ecam_Read (Bus, Slot, Fn, 16#04#);
                     begin
                        Ecam_Write (Bus, Slot, Fn, 16#04#, Cmd or 16#0004#);
                     end;
                     Put_String ("[W7] NVMe found 0x"); Put_Hex (Vid);
                     Put_String (":"); Put_Hex (Did);
                     Put_String (" bus="); Put_Dec (Bus);
                     Put_String (" BAR0=0x"); Put_Hex (Nvme_BAR0);
                     Put_String (ASCII.CR & ASCII.LF);
                     return 0;
                  end if;
               end;
            end loop;
         end loop;
      end loop;

      -- QEMU i440fx fallback (1b36:0010 @ 0xfebf0000, empirically determined).
      Nvme_BAR0 := 16#FEBF_0000#;
      Put_String ("[W7] NVMe not found via ECAM; QEMU fallback @0xFEBF0000" & ASCII.CR & ASCII.LF);
      return 0;
   end Init_NetServer_NVMe;

          function Map_NetServer_VSpace return Word is
      BI : constant BI_Access := Get_BootInfo;
      PML4_Slot    : constant Cap_Ref := Net_PML4_Slot;   -- VSpace root (PML4)
      PDPT_Slot    : constant Cap_Ref := Net_PDPT_Slot;
      PD_Slot      : constant Cap_Ref := Net_PD_Slot;   -- one PD covers 0..1GB (PDPT[0])
      PT_Lo_Slot   : constant Cap_Ref := Net_PT_Lo_Slot;   -- PT @ PD[2] (image 0x400000 + IPC 0x510000)
      PT_Mmio_Slot : constant Cap_Ref := Net_PT_Mmio_Slot;   -- PT @ PD[3] (MMIO 0x600000)
      ASID_Pool    : constant Cap_Ref := 6;     -- seL4_CapInitThreadASIDPool
      Net_BAR0     : Word := 0;   -- set from Nic_BAR0 after W2 discovery
      Net_Pages    : constant := 32;
      MMIO_VAddr   : constant Word := 16#600000#;
      IPC_VAddr    : constant Word := 16#510000#;
      Frame_Base   : constant Cap_Ref := MMIO_Frame_Base;
      RAM_UT, Dev_UT : Cap_Ref := 0;
      UT_PAddr, UT_Size_Bits, Offset_Frames, Total_Frames : Word := 0;
      Slot_Cur     : Cap_Ref := Frame_Base;
      Frame        : Cap_Ref;
      VAddr        : Word;
      I            : Word := 0;
      R            : Word := 0;
      Load_Status, Load_Entry : Word := 0;
      function NetServer_Elf_Start return Word
        with Import, Convention => C, External_Name => "schild_netserver_elf_start";
      function NetServer_Elf_Size return Word
        with Import, Convention => C, External_Name => "schild_netserver_elf_size";
   begin
      -- W2: discover the real NIC (ECAM scan; falls back to QEMU 82540EM).
      declare
         R0 : constant Word := Init_NetServer_NIC;
      begin
         if R0 /= 0 then
            Put_String ("[W2] Init_NetServer_NIC FAIL" & ASCII.CR & ASCII.LF);
         end if;
      end;
      Net_BAR0 := Nic_BAR0;

      -- W7: discover the NVMe controller (optional; storage disabled if absent).
      R := Init_NetServer_NVMe;

      -- 1. RAM untyped (>= 256 KB: VSpace objects + IPC + shared + 40-page image).
      for Idx in 1 .. N_UNTYPED loop
         if BI.all.Untyped_List (Idx).Size_Bits >= 18
           and then BI.all.Untyped_List (Idx).Is_Device = 0
           and then BI.all.Untyped_List (Idx).PAddr >= 16#800000#
         then
            RAM_UT := BI.all.Untyped_Start + Word (Idx - 1);
            exit;
         end if;
      end loop;
      if RAM_UT = 0 then
         Put_String ("[S8.2] FATAL: no RAM untyped for VSpace" & ASCII.CR & ASCII.LF);
         return 1;
      end if;

      -- 2. Retype VSpace objects: PML4, PDPT, PD, PT_lo, PT_mmio.
      R := Retype_Object (RAM_UT, Object_PML4, 0, CNode_Slot, 0, PML4_Slot, 1);
      if R /= 0 then return 2; end if;
      R := Retype_Object (RAM_UT, Object_PDPT, 0, CNode_Slot, 0, PDPT_Slot, 1);
      if R /= 0 then return 2; end if;
      R := Retype_Object (RAM_UT, Object_PageDirectory, 0, CNode_Slot, 0, PD_Slot, 1);
      if R /= 0 then return 2; end if;
      R := Retype_Object (RAM_UT, Object_PageTable, 0, CNode_Slot, 0, PT_Lo_Slot, 1);
      if R /= 0 then return 2; end if;
      R := Retype_Object (RAM_UT, Object_PageTable, 0, CNode_Slot, 0, PT_Mmio_Slot, 1);
      if R /= 0 then return 2; end if;

      -- 3. Bind the PML4 to an ASID.
      R := ASID_Pool_Assign (ASID_Pool, PML4_Slot);
      if R /= 0 then
         Put_String ("[S8.2] ASID assign FAIL"); Put_Hex (R);
         Put_String (ASCII.CR & ASCII.LF);
         return 2;
      end if;

      -- 4. Map PDPT -> PML4[0], PD -> PDPT[0], PTs -> PD[2]/PD[3].
      R := PDPT_Map (PDPT_Slot, PML4_Slot, 0);
      if R /= 0 then Put_String ("[S8.2] PDPTMap FAIL"); Put_Hex (R); Put_String (ASCII.CR & ASCII.LF); return 2; end if;
      R := Page_Directory_Map (PD_Slot, PML4_Slot, 0);
      if R /= 0 then Put_String ("[S8.2] PDMap FAIL"); Put_Hex (R); Put_String (ASCII.CR & ASCII.LF); return 2; end if;
      R := Page_Table_Map (PT_Lo_Slot, PML4_Slot, 16#400000#);
      if R /= 0 then Put_String ("[S8.2] PTLoMap FAIL"); Put_Hex (R); Put_String (ASCII.CR & ASCII.LF); return 2; end if;
      R := Page_Table_Map (PT_Mmio_Slot, PML4_Slot, MMIO_VAddr);
      if R /= 0 then Put_String ("[S8.2] PTMmioMap FAIL"); Put_Hex (R); Put_String (ASCII.CR & ASCII.LF); return 2; end if;

      -- 5. H87: Load_Elf netserver.elf into the NetServer VSpace (replaces the
      -- shared-image minting) + shared frame @0x560000 for ep/reply.
      declare
         Root_VSpace : constant Cap_Ref := Get_Root_VSpace;
      begin
         Load_Elf (NetServer_Elf_Start, NetServer_Elf_Size,
                   PML4_Slot, Root_VSpace, RAM_UT, CNode_Slot,
                   Net_Image_Frame_Base, Net_Mint_Offset, Load_Status, Load_Entry);
         if Load_Status /= 0 then
            Put_String ("[H87n] Load_Elf FAIL "); Put_Hex (Load_Status); Put_String (ASCII.CR & ASCII.LF);
            return 2;
         end if;
      end;
      Put_String ("[H87n] Load_Elf OK entry=0x"); Put_Hex (Load_Entry); Put_String (ASCII.CR & ASCII.LF);
      Net_Entry := Load_Entry;
      Net_Stack := 16#404018#;

      R := Retype_Object (RAM_UT, Object_Frame, 0, CNode_Slot, 0, Net_Shared_Frame_Slot, 1);
      if R /= 0 then Put_String ("[H87n] SharedRetype FAIL"); Put_Hex (R); Put_String (ASCII.CR & ASCII.LF); return 2; end if;
      R := Page_Map (Net_Shared_Frame_Slot, PML4_Slot, 16#560000#);
      if R /= 0 then Put_String ("[H87n] SharedMap FAIL"); Put_Hex (R); Put_String (ASCII.CR & ASCII.LF); return 2; end if;
      R := CNode_Mint (CNode_Slot, Net_Shared_Frame_Copy_Slot, 64,
                       CNode_Slot, Net_Shared_Frame_Slot, 64, 16#F#, 0);
      if R /= 0 then Put_String ("[H87n] SharedMint FAIL"); Put_Hex (R); Put_String (ASCII.CR & ASCII.LF); return 2; end if;
      R := Page_Map (Net_Shared_Frame_Copy_Slot, Get_Root_VSpace, 16#560000#);
      if R /= 0 then Put_String ("[H87n] SharedMapRoot FAIL"); Put_Hex (R); Put_String (ASCII.CR & ASCII.LF); return 2; end if;

      -- 6. Retype + map the NetServer IPC buffer frame (slot Net_IPC_Slot = 4104, vaddr 0x510000).
      R := Retype_Object (RAM_UT, Object_Frame, 0, CNode_Slot, 0, Net_IPC_Slot, 1);
      if R /= 0 then Put_String ("[S8.2] IpcRetype FAIL"); Put_Hex (R); Put_String (ASCII.CR & ASCII.LF); return 2; end if;
      R := Page_Map (Net_IPC_Slot, PML4_Slot, IPC_VAddr);
      if R /= 0 then Put_String ("[S8.2] IpcMap FAIL"); Put_Hex (R); Put_String (ASCII.CR & ASCII.LF); return 2; end if;

      -- 6.5: allocate + map the DMA window (9 x 4K @ 0x4C5000) for the e1000e
      -- RX/TX rings + buffers.  The exact physical address comes from
      -- Page_Get_Address, so the DMA descriptors and the CPU's virtual view
      -- are guaranteed to alias the same physical frames (fixes the ELF .bss
      -- non-contiguity bug where va + fixed_offset pointed at the wrong frame).
      declare
         DMA_VAddr  : constant Word := Schild_Platform_Config.Scratch_VA;
         DMA_Frames : constant Word := 9;
         DMA_UT     : Cap_Ref := 0;
         DMA_PAddr  : Word := 0;
         DMA_Bits   : Word := 0;
         Phys : Word := 0;
      begin
         --  Use the isolated 32-bit RAM tail (0x7E800000..0x7FFFFFFF, i.e.
         --  #127/#128 from the boot memory map) for the DMA window.  These
         --  chunks sit just below the PCIe MMIO window (0x80000000) and are
         --  untouched by Root Task / NVMe / Config Daemon, and their physical
         --  address is below 4 GB so the 32-bit RDBAL/TDBAH handles it.
         for Idx in 1 .. N_UNTYPED loop
            if BI.all.Untyped_List (Idx).Size_Bits >= 16
              and then BI.all.Untyped_List (Idx).Is_Device = 0
              and then BI.all.Untyped_List (Idx).PAddr >= 16#7E80_0000#
              and then BI.all.Untyped_List (Idx).PAddr <  16#8000_0000#
            then
               DMA_UT := BI.all.Untyped_Start + Word (Idx - 1);
               DMA_PAddr := BI.all.Untyped_List (Idx).PAddr;
               DMA_Bits := Word (BI.all.Untyped_List (Idx).Size_Bits);
               exit;
            end if;
         end loop;
         if DMA_UT = 0 then
            --  Fallback (QEMU / small-RAM platforms): any RAM untyped below
            --  4 GB large enough for 9 frames.
            for Idx in 1 .. N_UNTYPED loop
               if BI.all.Untyped_List (Idx).Size_Bits >= 16
                 and then BI.all.Untyped_List (Idx).Is_Device = 0
                 and then BI.all.Untyped_List (Idx).PAddr < 16#1_0000_0000#
               then
                  DMA_UT := BI.all.Untyped_Start + Word (Idx - 1);
                  DMA_PAddr := BI.all.Untyped_List (Idx).PAddr;
                  DMA_Bits := Word (BI.all.Untyped_List (Idx).Size_Bits);
                  exit;
               end if;
            end loop;
         end if;
         if DMA_UT = 0 then
            Put_String ("[S8.2] DMA: no separate untyped" & ASCII.CR & ASCII.LF);
            return 2;
         end if;
         Put_String ("[S8.2] DMA UT paddr=0x"); Put_Hex (DMA_PAddr);
         Put_String (" bits="); Put_Dec (DMA_Bits);
         Put_String (ASCII.CR & ASCII.LF);
         R := Retype_Object (DMA_UT, Object_Frame, 0, CNode_Slot, 0,
                             Net_DMA_Frame_Base, DMA_Frames);
         if R /= 0 then
            Put_String ("[S8.2] DMA retype FAIL"); Put_Hex (R);
            Put_String (ASCII.CR & ASCII.LF); return 2;
         end if;
         for J in 0 .. DMA_Frames - 1 loop
            R := Page_Map (Net_DMA_Frame_Base + Word (J), PML4_Slot,
                           DMA_VAddr + Word (J) * 16#1000#);
            if R /= 0 then
               Put_String ("[S8.2] DMA map FAIL"); Put_Hex (R);
               Put_String (ASCII.CR & ASCII.LF); return 2;
            end if;
         end loop;
         Phys := Page_Get_Address (Net_DMA_Frame_Base);
         if Phys < 16#1000# then
            Put_String ("[S8.2] DMA getaddr FAIL"); Put_Hex (Phys);
            Put_String (ASCII.CR & ASCII.LF); return 2;
         end if;
         Net_DMA_Phys := Phys;
         Put_String ("[S8.2] DMA window @0x4C5000 phys 0x");
         Put_Hex (Phys); Put_String (ASCII.CR & ASCII.LF);
         --  Step 1: verify every frame's PA is consecutive (0x7E800000, 0x7E801000, ...).
         for J in 1 .. DMA_Frames - 1 loop
            Phys := Page_Get_Address (Net_DMA_Frame_Base + Word (J));
            if Phys < 16#1000# then
               Put_String ("[S8.2] DMA getaddr FAIL"); Put_Hex (Phys);
               Put_String (ASCII.CR & ASCII.LF); return 2;
            end if;
            Put_String ("[S8.2] DMA frame "); Put_Dec (Word (J));
            Put_String (" phys 0x"); Put_Hex (Phys);
            Put_String (ASCII.CR & ASCII.LF);
         end loop;
      end;

      -- 7. Locate the device-untyped for BAR0, retype + map the MMIO frames.
      for Idx in 1 .. N_UNTYPED loop
         if BI.all.Untyped_List (Idx).Size_Bits > 0
           and then BI.all.Untyped_List (Idx).Is_Device = 1
         then
            UT_PAddr     := BI.all.Untyped_List (Idx).PAddr;
            UT_Size_Bits := Word (BI.all.Untyped_List (Idx).Size_Bits);
            if UT_Size_Bits < 64 then
               declare
                  Sz : constant Word := Shift_Left (Word (1), Natural (UT_Size_Bits));
               begin
                  if UT_PAddr <= Net_BAR0 and then Net_BAR0 < UT_PAddr + Sz then
                     Dev_UT := BI.all.Untyped_Start + Word (Idx - 1);
                     exit;
                  end if;
               end;
            end if;
         end if;
      end loop;
      if Dev_UT = 0 then
         Put_String ("[S8.2] FATAL: no device-untyped for BAR0" & ASCII.CR & ASCII.LF);
         return 1;
      end if;
      Offset_Frames := (Net_BAR0 - UT_PAddr) / 16#1000#;
      Total_Frames  := Offset_Frames + Word (Net_Pages);

      --  Consume the frames before BAR0 as don't-care 2MiB large pages (one
      --  slot per 512 pages) + a 4K remainder, so the slot window stays small.
      --  T580: the NVMe BAR0 sits in the SAME device-untyped BEFORE the NIC
      --  BAR0 (NVMe 0xE8000000 < NIC 0xE8200000), so retype its 8 pages into
      --  Nvme_Frame_Slot first, otherwise the don't-care offset swallows them.
      declare
         Nvme_Before : Word := 0;
         Split       : Boolean := False;
      begin
         if Nvme_BAR0 >= UT_PAddr and then Nvme_BAR0 < Net_BAR0 then
            Split := True;
            Nvme_Before := (Nvme_BAR0 - UT_PAddr) / 16#1000#;
            declare
               Big_B   : constant Word := Nvme_Before / 512;
               Small_B : constant Word := Nvme_Before mod 512;
            begin
               if Big_B > 0 then
                  R := Retype_Object (Dev_UT, Object_LargePage, 21, CNode_Slot, 0, Slot_Cur, Big_B);
                  if R /= 0 then Put_String ("[S8.2] NVMe-before retype FAIL"); Put_Hex (R); Put_String (ASCII.CR & ASCII.LF); return 2; end if;
                  Slot_Cur := Slot_Cur + Big_B;
               end if;
               if Small_B > 0 then
                  R := Retype_Object (Dev_UT, Object_Frame, 12, CNode_Slot, 0, Slot_Cur, Small_B);
                  if R /= 0 then Put_String ("[S8.2] NVMe-before retype FAIL"); Put_Hex (R); Put_String (ASCII.CR & ASCII.LF); return 2; end if;
                  Slot_Cur := Slot_Cur + Small_B;
               end if;
            end;
            R := Retype_Object (Dev_UT, Object_Frame, 12, CNode_Slot, 0, Nvme_Frame_Slot, 8);
            if R /= 0 then Put_String ("[S8.2] NVMe frames retype FAIL"); Put_Hex (R); Put_String (ASCII.CR & ASCII.LF); return 2; end if;
            Nvme_Frames_Ready := True;
         end if;

         declare
            Rest    : constant Word := Offset_Frames - Nvme_Before - (if Split then 8 else 0);
            Big_R   : constant Word := Rest / 512;
            Small_R : constant Word := Rest mod 512;
            Done    : Word := 0;
         begin
            if Big_R > 0 then
               R := Retype_Object (Dev_UT, Object_LargePage, 21, CNode_Slot, 0, Slot_Cur, Big_R);
               if R /= 0 then Put_String ("[S8.2] MMIO offset retype FAIL"); Put_Hex (R); Put_String (ASCII.CR & ASCII.LF); return 2; end if;
               Slot_Cur := Slot_Cur + Big_R;
            end if;
            while Done < Small_R loop
               declare
                  Chunk : constant Word := Word'Min (256, Small_R - Done);
               begin
                  R := Retype_Object (Dev_UT, Object_Frame, 12, CNode_Slot, 0, Slot_Cur, Chunk);
                  if R /= 0 then Put_String ("[S8.2] MMIO offset retype FAIL"); Put_Hex (R); Put_String (ASCII.CR & ASCII.LF); return 2; end if;
                  Slot_Cur := Slot_Cur + Chunk;
                  Done := Done + Chunk;
               end;
            end loop;
         end;
      end;

      --  Retype just the Net_Pages BAR frames into the MMIO slot window.
      R := Retype_Object (Dev_UT, Object_Frame, 12, CNode_Slot, 0, Slot_Cur, Word (Net_Pages));
      if R /= 0 then Put_String ("[S8.2] MMIO retype FAIL"); Put_Hex (R); Put_String (ASCII.CR & ASCII.LF); return 2; end if;

      for J in 0 .. Net_Pages - 1 loop
         R := Page_Map (Slot_Cur + Word (J), PML4_Slot,
                        MMIO_VAddr + Word (J) * 16#1000#);
         if R /= 0 then Put_String ("[S8.2] MMIO map FAIL"); Put_Hex (R); Put_String (ASCII.CR & ASCII.LF); return 2; end if;
      end loop;

      -- H86: remember the NIC untyped leftovers for the FS daemon's NVMe map.
      Nic_UT_Cap       := Dev_UT;
      Nic_UT_PAddr     := UT_PAddr;
      Nic_UT_Bits      := UT_Size_Bits;
      Nic_UT_Rem_Start := UT_PAddr + Total_Frames * 16#1000#;
      Next_Free_Slot   := Slot_Cur + Word (Net_Pages);
      Put_String ("[S8.2] BAR0=0x"); Put_Hex (Net_BAR0);
      Put_String (" UT=0x"); Put_Hex (UT_PAddr);
      Put_String (" off="); Put_Dec (Offset_Frames);
      Put_String (" tot="); Put_Dec (Total_Frames);
      Put_String (" rem=0x"); Put_Hex (Nic_UT_Rem_Start);
      Put_String (ASCII.CR & ASCII.LF);

      -- H86: the NVMe BAR0 is no longer mapped into the NetServer VSpace.
      -- Launch_FS_Daemon -> Map_Nvme_Into_FS maps it into the FS daemon and
      -- makes that daemon the single owner of the controller.

      Put_String ("[S8.2] NetServer VSpace ready (image+IPC+MMIO)" & ASCII.CR & ASCII.LF);
      return 0;
   end Map_NetServer_VSpace;





    function Init_NetServer_DMA return Word is
       BI : constant BI_Access := Get_BootInfo;
       Phys_Base : Word;
    begin
       if BI.all.User_Image_Frames_End <= BI.all.User_Image_Frames_Start then
          Put_String ("[S8.1C] FATAL: no user image frames in BootInfo" & ASCII.CR & ASCII.LF);
          return 1;
       end if;
       -- The first image frame maps virtual 0x400000; its physical base gives
       -- the virtual->physical offset used by schild_dma_phys for DMA.
       Phys_Base := Page_Get_Address (BI.all.User_Image_Frames_Start);
       if Phys_Base < 16#1000# then
          Put_String ("[S8.1C] PageGetAddress FAIL -> 0x");
          Put_Hex (Phys_Base); Put_String (ASCII.CR & ASCII.LF);
          return 2;
       end if;
       Net_Image_Phys := Phys_Base;
       Set_DMA_Offset (Phys_Base - 16#400000#);
       Put_String ("[S8.1C] image phys base 0x");
       Put_Hex (Phys_Base);
       Put_String ("  DMA offset 0x");
       Put_Hex (Phys_Base - 16#400000#);
       Put_String (ASCII.CR & ASCII.LF);
       return 0;
    end Init_NetServer_DMA;

    function Launch_NetServer return Word is
       BI : constant BI_Access := Get_BootInfo;
       Min_Size_Bits : constant Word := 20;  -- 1MB (skip tiny RAM chunks)
       UT1, UT3, UT4, UT5, UT6, UT7 : Cap_Ref := 0;
       Found    : Natural := 0;
       VSpace_Slot : constant Cap_Ref := Net_PML4_Slot;  -- NetServer VSpace (PML4)
       CNode_Slot  : constant Cap_Ref := 2;
       Net_IPC_VAddr : constant Word := 16#510000#;
       Fault_Slot  : constant Cap_Ref := Root_Fault_EP_Slot;  -- fault endpoint (root CSpace)
       -- MCS: scheduling context + reply object (root CSpace) + badged fault
       -- copy (root CSpace; MCS SetSpace resolves fault_ep in the CALLER's
       -- CSpace and copies it into the TCB).  The remaining slot constants
       -- (Net_EP_Slot, Net_TCB_Slot, Net_IPC_Slot, Net_SC_Slot, Net_Reply_Slot,
       -- Net_Fault_Root_Slot, Net_CSpace_Slot) come from the package spec.
       Net_CSpace_Bits : constant Word := 4;    -- 16 slots
       Root_CNode_Depth : constant Word := 64;  -- wordBits (guardSize 45 + radix 19)
       Net_EP_Cn    : constant Word := 1;       -- mint dest slot index (net_ep)
       Net_Reply_Cn : constant Word := 3;       -- mint dest slot index (reply)
       Net_Ping_Ntfn_Cn : constant Word := 2;   -- C9 heartbeat ping (badged ntfn)
       -- NetServer CSpace CPtrs: a retyped CNode has guardSize=0, so its slots
       -- are addressed from the top bits (slot N == CPtr N << 60).
       Net_EP_CPtr    : constant Word := 16#1000_0000_0000_0000#;  -- 1 << 60
       Net_Reply_CPtr : constant Word := 16#3000_0000_0000_0000#;  -- 3 << 60
       R : Word;

       function NetServer_Entry_Addr return Word
         with Import, Convention => C, External_Name => "schild_netserver_entry_addr";
       function NetServer_Stack_Addr return Word
         with Import, Convention => C, External_Name => "schild_netserver_stack_addr";
    begin
       -- Find untyped: UT1 (endpoint), UT3 (TCB), UT4 (IPC frame), UT5 (CNode).
       -- All MUST be RAM — kernel objects cannot be retyped from device memory.
       for I in 1 .. N_UNTYPED loop
          exit when Found >= 6;
          if BI.all.Untyped_List (I).Size_Bits > 0
            and then Word (BI.all.Untyped_List (I).Size_Bits) >= Min_Size_Bits
            and then BI.all.Untyped_List (I).PAddr >= 16#800000#
             and then BI.all.Untyped_List (I).PAddr <  16#20000000#
            and then BI.all.Untyped_List (I).Is_Device = 0
          then
             if UT1 = 0 then
                UT1 := BI.all.Untyped_Start + Word (I - 1);
                Found := Found + 1;
             elsif UT3 = 0 then
                UT3 := BI.all.Untyped_Start + Word (I - 1);
                Found := Found + 1;
             elsif UT4 = 0 then
                UT4 := BI.all.Untyped_Start + Word (I - 1);
                Found := Found + 1;
             elsif UT5 = 0 then
                UT5 := BI.all.Untyped_Start + Word (I - 1);
                Found := Found + 1;
             elsif UT6 = 0 then
                UT6 := BI.all.Untyped_Start + Word (I - 1);
                Found := Found + 1;
             elsif UT7 = 0 then
                UT7 := BI.all.Untyped_Start + Word (I - 1);
                Found := Found + 1;
             end if;
          end if;
       end loop;

       if Found < 6 then
          Put_String ("[S8.1D] FATAL: untyped exhausted" & ASCII.CR & ASCII.LF);
          return 1;
       end if;

       -- 1. net_ep endpoint at slot Net_EP_Slot (4102)
       Put_String ("[S8.1D] net_ep@4102... ");
       R := Retype_Object (UT1, Object_Endpoint, 0, CNode_Slot, 0, Net_EP_Slot, 1);
       Put_Hex (R); Put_String (ASCII.CR & ASCII.LF);
       if R /= 0 then return 2; end if;

   --  H88: badged copy of Net endpoint in root CSpace (badge=Role_Root*256+Level_Root=4, R2 root).
   Put_String ("[H88] Mint badged Net_EP @4177... ");
   R := CNode_Mint (CNode_Slot, Root_Net_EP_Badged_Slot, Root_CNode_Depth,
                    CNode_Slot, Net_EP_Slot, Root_CNode_Depth, 16#F#,
                    Role_Root * 256 + Level_Root);
   Put_Hex (R); Put_String (ASCII.CR & ASCII.LF);
   if R /= 0 then return 2; end if;

       -- 2. NetServer TCB at slot 201
       Put_String ("[S8.1D] NetTCB@4103... ");
       R := Retype_Object (UT3, Object_TCB, 0, CNode_Slot, 0, Net_TCB_Slot, 1);
       Put_Hex (R); Put_String (ASCII.CR & ASCII.LF);
       if R /= 0 then return 2; end if;        -- 4.5. Create NetServer's own CSpace (CNode) and mint the minimal caps.
        Put_String ("[S8.1D] NetCNode@4105... ");
        R := Retype_Object (UT5, Object_CNode, Net_CSpace_Bits, CNode_Slot, 0, Net_CSpace_Slot, 1);
        Put_Hex (R); Put_String (ASCII.CR & ASCII.LF);
        if R /= 0 then return 2; end if;

        Put_String ("[S8.1D] Mint net_ep... ");
        R := CNode_Mint (Net_CSpace_Slot, Net_EP_Cn, Net_CSpace_Bits,
                         CNode_Slot, Net_EP_Slot, Root_CNode_Depth, 16#F#, 0);
        Put_Hex (R); Put_String (ASCII.CR & ASCII.LF);
        if R /= 0 then return 2; end if;

        -- MCS: mint a BADGED fault copy into the ROOT CSpace (slot Net_Fault_Root_Slot = 4113).  On MCS
        -- SetSpace resolves fault_ep in the CALLER's (root) CSpace and copies it
        -- into the TCB, so it must be a root-CSpace CPtr (not NetServer's).
        Put_String ("[S8.1D] Mint badged fault (root@4113)... ");
        R := CNode_Mint (CNode_Slot, Net_Fault_Root_Slot, Root_CNode_Depth,
                         CNode_Slot, Fault_Slot, Root_CNode_Depth, 16#F#, 16#E2#);
        Put_Hex (R); Put_String (ASCII.CR & ASCII.LF);
        if R /= 0 then return 2; end if;

        -- MCS: scheduling context + reply object, configure + bind.
        R := Setup_MCS_Thread (BI.all.SchedControl_Start, UT6, UT7,
                               Net_SC_Slot, Net_Reply_Slot, Net_TCB_Slot,
                               NetServer_Budget_Us, NetServer_Period_Us,
                               NetServer_SC_Badge);
        Put_Hex (R); Put_String (ASCII.CR & ASCII.LF);
        if R /= 0 then return 2; end if;

        Put_String ("[S8.1D] Mint reply into Net CSpace slot 3... ");
        R := CNode_Mint (Net_CSpace_Slot, Net_Reply_Cn, Net_CSpace_Bits,
                         CNode_Slot, Net_Reply_Slot, Root_CNode_Depth, 16#F#, 0);
        Put_Hex (R); Put_String (ASCII.CR & ASCII.LF);
        if R /= 0 then return 2; end if;

        -- C9: badged ping_ntfn (badge=1, domain-id) into the Net CSpace CPtr=2.
        R := CNode_Mint (Net_CSpace_Slot, Net_Ping_Ntfn_Cn, Net_CSpace_Bits,
                         CNode_Slot, Net_Ping_Ntfn_Slot, Root_CNode_Depth, 16#F#, 1);
        Put_Hex (R); Put_String (ASCII.CR & ASCII.LF);
        if R /= 0 then return 2; end if;

        -- 5. SetSpace (fault = badged root CPtr 4113, cspace=4105, vspace=4106).
       Put_String ("[S8.1D] SetSpace... ");
       R := TCB_Set_Fault_Handler (Net_TCB_Slot, Net_Fault_Root_Slot,
                                    Net_CSpace_Slot, 0, VSpace_Slot, 0);
       Put_Hex (R); Put_String (ASCII.CR & ASCII.LF);
       if R /= 0 then return 2; end if;

       -- 6. SetIPCBuffer
       Put_String ("[S8.1D] SetIPCBuffer... ");
       R := TCB_Set_IPC_Buffer (Net_TCB_Slot, Net_IPC_Slot, Net_IPC_VAddr);
       Put_Hex (R); Put_String (ASCII.CR & ASCII.LF);
       if R /= 0 then return 2; end if;

       -- 7. Write registers (RIP + RSP)
       Put_String ("[S8.1D] WriteRegs... ");
       R := TCB_Write_Registers (Net_TCB_Slot, Net_Entry, Net_Stack);
       Put_Hex (R); Put_String (ASCII.CR & ASCII.LF);
       if R /= 0 then return 2; end if;

       -- 8. H87 Stage 1: write ep/reply into the NetServer shared frame @0x560000.
       declare
          procedure C_Net_Shared_Write (EP, Reply : Word)
            with Import, Convention => C, External_Name => "schild_net_shared_write";
       begin
          C_Net_Shared_Write (Net_EP_CPtr, Net_Reply_CPtr);
       end;

       -- 9. Resume NetServer
       Put_String ("[S8.1D] Resume... ");
       R := TCB_Resume (Net_TCB_Slot);
       Put_Hex (R); Put_String (ASCII.CR & ASCII.LF);
       if R /= 0 then return 2; end if;

       -- Health Monitoring: remember NetServer TCB/entry/stack for restart.
       Net_TCB_Cap := Net_TCB_Slot;
       --  Net_Entry/Net_Stack already set by Map_NetServer_VSpace (Load_Entry/0x404018).

       -- 10. Yield to let NetServer start its Recv loop
       Yield;

       -- 11. IPC test: Call op=0 (init) -> expect reply status 0
       Put_String ("[S8.1D] IPC Call (init)... ");
       R := Call_IPC (Net_EP_Slot, 0, Net_DMA_Phys);
       Put_Hex (R); Put_String (ASCII.CR & ASCII.LF);
       Put_String ("[S8.1D] Reply status: ");
       Put_Hex (Read_IPC_MR0); Put_String (ASCII.CR & ASCII.LF);

       Put_String ("[S8.1D] NetServer launched" & ASCII.CR & ASCII.LF);
       Schild_HM_Model.Launch (HM_St, Schild_HM_Model.HM_NetServer);
       Schild_Launch_Model.Launch
         (Launch_St, Schild_Launch_Model.NetServer, Natural (Net_Fault_Root_Slot));
       return 0;
    end Launch_NetServer;

    -- ==========================================================================
    -- Stage 8.3: wire the e1000e IRQ to a (badged) Notification.
    --   notification@4116 → badged copy@4118 (badge 0xE1) → IRQHandler@4117.
    -- The Root Task's idle loop waits on the badge, forwards a poll_rx Call to
    -- the NetServer (which reads ICR and dispatches), then acks the IRQ.
    -- ==========================================================================
    function Init_NetServer_IRQ return Word is
       BI : constant BI_Access := Get_BootInfo;
       IRQ_Control_Slot : constant Cap_Ref := 4;    -- seL4_CapIRQControl
       -- Slot constants (IRQ_Ntfn_Slot, IRQ_Handler_Slot, IRQ_Ntfn_Badged_Slot)
       -- come from the package specification's slot map.
       Root_Depth       : constant Word := 64;      -- wordBits (root CNode)
       -- QEMU e1000 (82540EM @ PCI 00:03.0) INTx -> PIIX3 PIRQ -> GSI.
       -- GSI=11 is the documented QEMU default for the i440fx e1000; MUST be
       -- validated on a tap/socket backend or real hardware (T580), where the
       -- PCI-scan + MSI detection path is required anyway (TODO P1).
       Net_GSI      : constant Word := 11;
       Net_IOAPIC   : constant Word := 0;
       Net_Level    : constant Word := 1;   -- level-triggered
       Net_Polarity : constant Word := 0;   -- active-high (MADT ISO flags 0xd)
       Net_IRQ_Id   : constant Word := 0;   -- relative to irq_user_min(16)
       UT : Cap_Ref := 0;
       R  : Word;
    begin
       -- 1. RAM untyped for the notification object.
       for I in 1 .. N_UNTYPED loop
          if BI.all.Untyped_List (I).Size_Bits >= 24
            and then BI.all.Untyped_List (I).Is_Device = 0
            and then BI.all.Untyped_List (I).PAddr >= 16#1000_0000#  -- >= 256 MB
          then
             UT := BI.all.Untyped_Start + Word (I - 1);
             exit;
          end if;
       end loop;
       if UT = 0 then
          Put_String ("[S8.3] FATAL: no RAM untyped for IRQ notification" & ASCII.CR & ASCII.LF);
          return 1;
       end if;

       -- 2. Notification object @ 4116.
       R := Retype_Object (UT, Object_Notification, 0, CNode_Slot, 0, IRQ_Ntfn_Slot, 1);
       if R /= 0 then
          Put_String ("[S8.3] Retype notification FAIL"); Put_Hex (R);
          Put_String (ASCII.CR & ASCII.LF); return 2;
       end if;

       -- 3. Badged copy @ 4118 (badge 0x0001, bit 0 = e1000e) so the passive
       -- loop can tell the e1000e IRQ apart from the PIT timer (bit 1, 0x0002).
        R := CNode_Mint (CNode_Slot, IRQ_Ntfn_Badged_Slot, Root_Depth,
                         CNode_Slot, IRQ_Ntfn_Slot, Root_Depth, 16#F#, 16#0001#);
        if R /= 0 then
           Put_String ("[S8.3] Mint badge FAIL"); Put_Hex (R);
           Put_String (ASCII.CR & ASCII.LF); return 3;
        end if;


       -- 4. IRQHandler @ 4117.  W2: MSI for the real I219-V, IOAPIC INTx for
       -- the QEMU 82540EM fallback.
       if Nic_Is_Real then
          declare
            Msg_Handle : constant Word := 16#30#;
            Msg_Irq    : constant Word := 0;        -- relative index (vector = irq+0x30)
          begin
             R := IRQ_Control_Get_MSI (IRQ_Control_Slot, IRQ_Handler_Slot, Root_Depth,
                                       Nic_Bus, Nic_Dev, Nic_Func, Msg_Handle, Msg_Irq,
                                       CNode_Slot);
             if R /= 0 then
                Put_String ("[S8.3] IRQControl_GetMSI FAIL"); Put_Hex (R);
                Put_String (ASCII.CR & ASCII.LF); return 4;
             end if;
             if not Program_MSI (Nic_Bus, Nic_Dev, Nic_Func, Msg_Handle) then
                Put_String ("[S8.3] MSI capability program FAIL" & ASCII.CR & ASCII.LF);
                return 6;
             end if;
             Put_String ("[S8.3] e1000e MSI programmed (vector 0x30)" & ASCII.CR & ASCII.LF);
          end;
       else
          R := IRQ_Control_Get_IOAPIC (IRQ_Control_Slot, IRQ_Handler_Slot, Root_Depth,
                                       Net_IOAPIC, Net_GSI, Net_Level, Net_Polarity,
                                       Net_IRQ_Id, CNode_Slot);
          if R /= 0 then
             Put_String ("[S8.3] IRQControl_Get FAIL"); Put_Hex (R);
             Put_String (ASCII.CR & ASCII.LF); return 4;
          end if;
       end if;

       -- 5. Bind the IRQ handler to the badged notification.
       R := IRQ_Handler_Set_Notification (IRQ_Handler_Slot, IRQ_Ntfn_Badged_Slot);
       if R /= 0 then
          Put_String ("[S8.3] SetNotification FAIL"); Put_Hex (R);
          Put_String (ASCII.CR & ASCII.LF); return 5;
       end if;

        Put_String ("[S8.3] e1000e IRQ wired: ntfn@4118 (badge 0x0001), handler@4117, GSI=");
        Put_Dec (Net_GSI);
        Put_String (ASCII.CR & ASCII.LF);
         --  First Ack: SetNotification + a primary IRQHandler_Ack = unmask the
         --  MSI on vector 0x30.  seL4 masks the IRQ on delivery, but the initial
         --  state after GetMSI/GetIOAPIC + SetNotification is also masked, so
         --  without this first Ack neither MSI nor INTx ever reaches the bound
         --  notification (the passive loop sees silence).  Mirrors
         --  Init_Timer_IRQ's "First Ack after wiring".
        declare
           A : Word := IRQ_Handler_Ack (IRQ_Handler_Slot);
        begin null; end;
        return 0;
   end Init_NetServer_IRQ;

   -- ==========================================================================
   -- R15 Step 2: HPET timer 0 IRQ (non-legacy GSI 2).  The HPET frame is already
   -- mapped at 0x4C2000 by Map_Hpet.  Mint a badged timer NTFN (bit 1, 0x0002),
   -- route GSI 2 through the IOAPIC, and program timer 0 as a 10 ms periodic
   -- tick (edge, GSI 2).  The passive loop handles badge bit 1 + Acks this cap.
   -- ==========================================================================
   function Init_Timer_IRQ return Word is
      IRQ_Control_Slot : constant Cap_Ref := 4;    -- seL4_CapIRQControl
      Root_Depth       : constant Word := 64;
      Timer_GSI        : constant Word := 2;       -- HPET timer 0 non-legacy route
      Timer_IOAPIC     : constant Word := 0;
      Timer_Level      : constant Word := 0;       -- edge-triggered (HPET auto-pulses each period)
      Timer_Polarity   : constant Word := 0;       -- active-high (QEMU HPET raises HIGH)
      Timer_IRQ_Id     : constant Word := 1;       -- relative index (vector = irq+0x30)
      Hpet_VAddr       : constant Word := 16#4C2000#;
      Period_Fs        : Word := MMIO_Read32 (Hpet_VAddr + 16#04#);
      Ticks            : Word;
      R                : Word;
   begin
      --  1. Badged timer NTFN (bit 1, 0x0002) from the base IRQ notification.
      R := CNode_Mint (CNode_Slot, Ntfn_Timer_Badged_Slot, Root_Depth,
                       CNode_Slot, IRQ_Ntfn_Slot, Root_Depth, 16#F#, 16#0002#);
      if R /= 0 then
         Put_String ("[TIMER] mint badge FAIL"); Put_Hex (R);
         Put_String (ASCII.CR & ASCII.LF); return 1;
      end if;

      --  2. IRQ handler via MSI (FSB delivery; Timer 0 has no IOAPIC route).
      R := IRQ_Control_Get_MSI (IRQ_Control_Slot, Timer_IRQ_Handler_Slot, Root_Depth,
                                0, 0, 0, 0, Timer_IRQ_Id, CNode_Slot);
      if R /= 0 then
         Put_String ("[TIMER] GetMSI FAIL"); Put_Hex (R);
         Put_String (ASCII.CR & ASCII.LF); return 2;
      end if;

       --  3. Bind the timer IRQ handler to the bound notification (badge 0x2).
       R := IRQ_Handler_Set_Notification (Timer_IRQ_Handler_Slot, Ntfn_Timer_Badged_Slot);
      if R /= 0 then
         Put_String ("[TIMER] SetNotification FAIL"); Put_Hex (R);
         Put_String (ASCII.CR & ASCII.LF); return 3;
      end if;

      --  4. Program HPET timer 0: periodic 10 ms, edge, route GSI 2.
      --  Diagnostic: read the HPET general state before programming.
      Put_String ("[TIMER] gencap="); Put_Hex (MMIO_Read32 (Hpet_VAddr + 16#00#));
      Put_String (" gencfg="); Put_Hex (MMIO_Read32 (Hpet_VAddr + 16#10#));
      Put_String (ASCII.CR & ASCII.LF);

      if Period_Fs = 0 then
         Period_Fs := 69_841_279;  -- 14.31818 MHz fallback (QEMU: 100 MHz)
      end if;
      Ticks := 10_000_000_000_000 / Period_Fs;  -- 10 ms = 10^13 fs / Period_Fs
      --  FSB/MSI delivery: Timer 0 has no IOAPIC route (INT_ROUTE_CAP=0) but is
      --  FSB-capable (FSB_INT_DEL_CAP=1).  Write the LAPIC MSI address+vector and
      --  enable FSB delivery.  Stop + zero the counter first (no 32-bit wrap).
      MMIO_Write32 (Hpet_VAddr + 16#10#, 0);               -- main counter off
      MMIO_Write32 (Hpet_VAddr + 16#F0#, 0);               -- main counter low  = 0
      MMIO_Write32 (Hpet_VAddr + 16#F4#, 0);               -- main counter high = 0
      MMIO_Write32 (Hpet_VAddr + 16#20#, 1);               -- clear stale Timer 0 INT_STS
      --  FSB_INT_ADDR = LAPIC MSI address with the BSP's APIC ID in bits [19:12]
      --  (Destination ID 0 is dropped by the chipset if the BSP's APIC ID is
      --  non-zero, as on Kaby Lake-R).
      MMIO_Write32 (Hpet_VAddr + 16#114#, 16#FEE00000# or (C_Get_Apic_Id * 16#1000#));
      MMIO_Write32 (Hpet_VAddr + 16#110#, 16#31#);         -- FSB_INT_VAL (data) = vector 49 (second)
      --  Config written ONCE with FSB_EN(bit14)|VAL_SET(bit6)|TYPE periodic(bit3)
      --  |INT_ENB(bit2) so VAL_SET_CNF is still set when the comparator is written.
      --  The previous two-step (0x4048 then 0x400C) cleared VAL_SET with the second
      --  write, so the hardware re-wrote the period instead of arming the initial
      --  value — the accumulator never fired (Intel PCH periodic sequence).
      MMIO_Write32 (Hpet_VAddr + 16#100#, 16#404C#);
      --  Comparator (64-bit): write the LOW word FIRST, then the HIGH word (the
      --  HIGH write latches the 64-bit value on this PCH — the HIGH-first order
      --  left the comparator at a garbage value ~742M ticks ahead).  Initial fire
      --  time = MAIN_CNT + period (0 + Ticks), then the period itself (accumulator).
      MMIO_Write32 (Hpet_VAddr + 16#108#, Ticks);          -- initial (0 + Ticks)
      MMIO_Write32 (Hpet_VAddr + 16#10C#, 0);              -- comparator high = 0
      MMIO_Write32 (Hpet_VAddr + 16#108#, Ticks);          -- period
      MMIO_Write32 (Hpet_VAddr + 16#10C#, 0);              -- comparator high = 0
      MMIO_Write32 (Hpet_VAddr + 16#10#, 1);               -- ENABLE_CNF (start)

      --  Diagnostic: busy-wait ~50 ms, then read back the timer 0 config and the
      --  main counter to see whether the comparator actually fired (INT_STS bit 0).
      declare
         T0 : Word := MMIO_Read32 (Hpet_VAddr + 16#F0#);
         T1 : Word := T0;
      begin
         loop
            T1 := MMIO_Read32 (Hpet_VAddr + 16#0F0#);
            exit when T1 - T0 >= 5_000_000;  -- ~50 ms @ 100 MHz
         end loop;
      end;
      Put_String ("[TIMER] gencfg="); Put_Hex (MMIO_Read32 (Hpet_VAddr + 16#10#));
      Put_String (" cfg="); Put_Hex (MMIO_Read32 (Hpet_VAddr + 16#100#));
      Put_String (" cmp="); Put_Hex (MMIO_Read32 (Hpet_VAddr + 16#108#));
      Put_String (" isr="); Put_Hex (MMIO_Read32 (Hpet_VAddr + 16#20#));
      Put_String (" counter="); Put_Hex (MMIO_Read32 (Hpet_VAddr + 16#F0#));
      declare
         ML  : Word := Map_Lapic;
         Irr : Word := 0;
      begin
         if ML = 0 then
            Irr := MMIO_Read32 (16#4C3210#);  -- LAPIC IRR, vectors 0x20..0x3F
         end if;
         Put_String (" irr="); Put_Hex (Irr);
      end;
      Put_String (ASCII.CR & ASCII.LF);

      Put_String ("[TIMER] HPET timer 0 wired (FSB/MSI vector 0x31, 10 ms, ticks=");
      Put_Dec (Ticks); Put_String (")" & ASCII.CR & ASCII.LF);
      --  First Ack after wiring: unmask the IOAPIC pin before the passive loop
      --  (seL4 masks the pin on the first delivered interrupt).
      declare
         A : Word := IRQ_Handler_Ack (Timer_IRQ_Handler_Slot);
      begin null; end;
      return 0;
   end Init_Timer_IRQ;

   procedure Clear_Timer_ISR is
      Hpet_VAddr : constant Word := 16#4C2000#;
   begin
      MMIO_Write32 (Hpet_VAddr + 16#20#, 1);   -- clear Timer 0 INT_STS (level)
   end Clear_Timer_ISR;

   -- ==========================================================================
    -- Stage 8.4: shared DMA frame for large-frame transfer (no MR limit).
    --   Retype a 4KB frame @4125, mint a copy @4126, map the original into the
    --   Root VSpace and the copy into the NetServer VSpace, both at 0x52A000
    --   (moved off 0x520000, now the R4 per-level MLS ring region).
    --   Both processes then exchange frames > 960 B through this shared page.
    -- ==========================================================================
    function Init_NetServer_Shared_Frame return Word is
       BI : constant BI_Access := Get_BootInfo;
       Shared_Slot  : constant Cap_Ref := Shared_Frame_Slot;
       Shared_Copy  : constant Cap_Ref := Shared_Frame_Copy_Slot;
       Shared_VAddr : constant Word := 16#52A000#;
       Root_VSpace  : constant Cap_Ref := Get_Root_VSpace;    -- seL4_CapInitThreadVSpace
       Net_VSpace   : constant Cap_Ref := Net_PML4_Slot;  -- NetServer PML4
       Root_Depth   : constant Word := 64;
       UT : Cap_Ref := 0;
       R  : Word;
    begin
       -- 1. RAM untyped (>= 1MB) for the shared frame.
       for I in 1 .. N_UNTYPED loop
          if BI.all.Untyped_List (I).Size_Bits >= 20
            and then BI.all.Untyped_List (I).Is_Device = 0
            and then BI.all.Untyped_List (I).PAddr >= 16#800000#
          then
             UT := BI.all.Untyped_Start + Word (I - 1);
             exit;
          end if;
       end loop;
       if UT = 0 then
          Put_String ("[S8.4] FATAL: no RAM untyped for shared frame" & ASCII.CR & ASCII.LF);
          return 1;
       end if;

       -- 2. Retype a 4KB frame @ 4125.
       R := Retype_Object (UT, Object_Frame, 0, CNode_Slot, 0, Shared_Slot, 1);
       if R /= 0 then return 2; end if;

       -- 3. Mint a copy @ 4126 (a frame cap maps once per cap).
       R := CNode_Mint (CNode_Slot, Shared_Copy, Root_Depth,
                        CNode_Slot, Shared_Slot, Root_Depth, 16#F#, 0);
       if R /= 0 then return 3; end if;

       -- 4. Map @ 4125 into the Root VSpace @ 0x520000.
       R := Page_Map (Shared_Slot, Root_VSpace, Shared_VAddr);
       if R /= 0 then return 4; end if;

       -- 5. Map @ 4126 into the NetServer VSpace @ 0x520000.
       R := Page_Map (Shared_Copy, Net_VSpace, Shared_VAddr);
       if R /= 0 then return 5; end if;

       Put_String ("[S8.4] shared frame mapped @0x520000 (both VSpaces)" & ASCII.CR & ASCII.LF);
       return 0;
    end Init_NetServer_Shared_Frame;

    -- Stage 8.4 demo: round-trip a 64-byte frame through the shared DMA frame.
    -- Uses 'Address (forbidden in SPARK On), so it lives in this Off body.
    function Demo_Shared_Frame return Word is
       Frame : array (0 .. 63) of U8 := (others => 16#AA#);
       LR    : Word := 0;
       Echo  : Word := 0;
    begin
       Frame (0) := 16#5A#;
       Shared_Copy_To (Frame'Address, 64);
       LR := Call_IPC (Net_EP_Slot, 2, 64);
       Echo := Read_IPC_MR1;
       Put_String ("[S8.4] tx_frame echo: 0x");
       Put_Hex (Echo);
       Put_String ("  (expect 0x5A)" & ASCII.CR & ASCII.LF);
       return LR;
    end Demo_Shared_Frame;

    -- ==========================================================================
    -- R4: per-level MLS SPSC rings + directional (RO/RW) mapping.
    --   Retype 5 data frames D[0..4] (Tail+Data) + 5 cursor frames C[0..4]
    --   (Head), mint each, then map with hard VM rights:
    --     D[L] -> Root VSpace RW (producer writes), NetServer VSpace RO;
    --     C[L] -> NetServer VSpace RW (consumer writes), Root VSpace RO.
    --   Addresses: D[L] = 0x520000 + L*0x1000, C[L] = 0x525000 + L*0x1000.
    --   Slots: frames 4130..4139, mints 4140..4149.  FS daemon uses +64..+74
    --   (4160..4170); do not collide with MLS mint range.
    -- ==========================================================================
    function Init_Mls_Rings return Word is
       BI : constant BI_Access := Get_BootInfo;
       Root_VSpace : constant Cap_Ref := Get_Root_VSpace;    -- seL4_CapInitThreadVSpace
       Net_VSpace  : constant Cap_Ref := Net_PML4_Slot;  -- NetServer PML4
       Root_Depth  : constant Word := 64;
       -- seL4 VM-rights word (CapRights layout): bit0=Write, bit1=Read.
       RW : constant Word := 3;  -- seL4_ReadWrite = Read|Write (0x03)
       RO : constant Word := 2;  -- seL4_CanRead = Read (0x02), NOT 1 (= Write!)
       Data_Base : constant Word := 16#520000#;
       Head_Base : constant Word := 16#525000#;
       UT : Cap_Ref := 0;
       R  : Word;
    begin
       -- 1. RAM untyped (>= 1MB) for the 10 frames.
       for I in 1 .. N_UNTYPED loop
          if BI.all.Untyped_List (I).Size_Bits >= 20
            and then BI.all.Untyped_List (I).Is_Device = 0
            and then BI.all.Untyped_List (I).PAddr >= 16#800000#
          then UT := BI.all.Untyped_Start + Word (I - 1); exit; end if;
       end loop;
       if UT = 0 then
          Put_String ("[R4] FATAL: no RAM untyped for MLS rings" & ASCII.CR & ASCII.LF);
          return 1;
       end if;
       -- 2. Retype + mint + map each of the 5 levels.
       for L in 0 .. 4 loop
          R := Retype_Object (UT, Object_Frame, 0, CNode_Slot, 0, MLS_Rings_Data_Base + Word (L), 1);
          if R /= 0 then return 2; end if;
          R := Retype_Object (UT, Object_Frame, 0, CNode_Slot, 0, MLS_Rings_Head_Base + Word (L), 1);
          if R /= 0 then return 3; end if;
          R := CNode_Mint (CNode_Slot, MLS_Rings_Data_Mint_Base + Word (L), Root_Depth,
                           CNode_Slot, MLS_Rings_Data_Base + Word (L), Root_Depth, 16#F#, 0);
          if R /= 0 then return 4; end if;
          R := CNode_Mint (CNode_Slot, MLS_Rings_Head_Mint_Base + Word (L), Root_Depth,
                           CNode_Slot, MLS_Rings_Head_Base + Word (L), Root_Depth, 16#F#, 0);
          if R /= 0 then return 5; end if;
          -- D[L]: producer (Root) RW, consumer (NetServer) RO.
          R := Page_Map_Rights (MLS_Rings_Data_Base + Word (L), Root_VSpace,
                                Data_Base + Word (L) * 16#1000#, RW);
          if R /= 0 then return 6; end if;
          R := Page_Map_Rights (MLS_Rings_Data_Mint_Base + Word (L), Net_VSpace,
                                Data_Base + Word (L) * 16#1000#, RO);
          if R /= 0 then return 7; end if;
          -- C[L]: consumer (NetServer) RW, producer (Root) RO.
          R := Page_Map_Rights (MLS_Rings_Head_Mint_Base + Word (L), Net_VSpace,
                                Head_Base + Word (L) * 16#1000#, RW);
          if R /= 0 then return 8; end if;
          R := Page_Map_Rights (MLS_Rings_Head_Base + Word (L), Root_VSpace,
                                Head_Base + Word (L) * 16#1000#, RO);
          if R /= 0 then return 9; end if;
       end loop;
       Put_String ("[R4] 5 per-level MLS rings mapped (RO/RW split)" & ASCII.CR & ASCII.LF);
       return 0;
    end Init_Mls_Rings;

   -- Audit H65/H86 Stage 1: FS daemon in separate PML4 (NetServer pattern).
   -- H86: map the NVMe BAR0 into the FS daemon VSpace (ownership migration).
   -- The NetServer used to map and initialize NVMe; two Init_MMIO on one
   -- controller is a race.  Here the frames are retyped from the same
   -- device-untyped the NIC used (continuing after the NIC frames) and mapped
   -- at 0x620000 inside the FS daemon PML4.  Returns 0 when the controller is
   -- absent or mapped, 1 on a hard failure.
   function Map_Nvme_Into_FS (PML4 : Cap_Ref; Frames_Base : Cap_Ref) return Word is
      BI         : constant BI_Access := Get_BootInfo;
      Dev_UT     : Cap_Ref := 0;
      Off_Frames : Word := 0;
      Rem_Start  : Word := 0;
      Pages      : constant Word := 8;             -- 32 KB (BAR0 is 8 KB)
      VAddr      : constant Word := 16#620000#;
      Created    : Word := 0;
      Start      : constant Cap_Ref :=
        (if Next_Free_Slot /= 0 then Next_Free_Slot else Frames_Base);
      Slot       : Cap_Ref := Start;
      R          : Word;
      procedure Nvme_Set_Mmio (Base : Word)
        with Import, Convention => C, External_Name => "schild_nvme_set_mmio";
   begin
      Put_String ("[FS] NVMe BAR0 phys=0x"); Put_Hex (Nvme_BAR0);
      Put_String ("  rem_start=0x"); Put_Hex (Nic_UT_Rem_Start);
      Put_String (ASCII.CR & ASCII.LF);
      if Nvme_BAR0 = 0 then
         Put_String ("[FS] NVMe: no BAR0 (storage disabled)" & ASCII.CR & ASCII.LF);
         return 0;
      end if;

      --  T580 fast path: the NVMe frames were retyped early into
      --  Nvme_Frame_Slot (before the NIC don't-care offset swallowed them).
      --  Just map them into the FS daemon VSpace.
      if Nvme_Frames_Ready then
         for J in 0 .. Pages - 1 loop
            R := Page_Map (Nvme_Frame_Slot + Word (J), PML4,
                           VAddr + Word (J) * 16#1000#);
            if R /= 0 then
               Put_String ("[FS] NVMe map FAIL"); Put_Hex (R);
               Put_String (ASCII.CR & ASCII.LF);
               return 1;
            end if;
         end loop;
         Nvme_Set_Mmio (VAddr);
         Put_String ("[FS] NVMe BAR0 mapped @0x"); Put_Hex (VAddr);
         Put_String (ASCII.CR & ASCII.LF);
         return 0;
      end if;

      -- Case A: same device-untyped as the NIC (QEMU i440fx style), continuing
      -- after the NIC frames the root task already retyped.
      if Nic_UT_Cap /= 0 and then Nic_UT_Bits < 64 then
         declare
            UT_End : constant Word :=
              Nic_UT_PAddr + Shift_Left (Word (1), Natural (Nic_UT_Bits));
         begin
            if Nvme_BAR0 >= Nic_UT_Rem_Start and then Nvme_BAR0 < UT_End then
               Dev_UT    := Nic_UT_Cap;
               Rem_Start := Nic_UT_Rem_Start;
            end if;
         end;
      end if;

      -- Case B: a separate device-untyped (T580: NIC and NVMe in distinct
      -- PCI windows).  Nothing was retyped from it yet, so it starts at PAddr.
      if Dev_UT = 0 then
         for Idx in 1 .. N_UNTYPED loop
            if BI.all.Untyped_List (Idx).Size_Bits > 0
              and then BI.all.Untyped_List (Idx).Size_Bits < 64
              and then BI.all.Untyped_List (Idx).Is_Device = 1
            then
               declare
                  NP : constant Word := BI.all.Untyped_List (Idx).PAddr;
                  NB : constant Word := Word (BI.all.Untyped_List (Idx).Size_Bits);
                  Sz : constant Word := Shift_Left (Word (1), Natural (NB));
               begin
                  if NP <= Nvme_BAR0 and then Nvme_BAR0 < NP + Sz then
                     Dev_UT    := BI.all.Untyped_Start + Word (Idx - 1);
                     Rem_Start := NP;
                     exit;
                  end if;
               end;
            end if;
         end loop;
      end if;

      if Dev_UT = 0 then
         Put_String ("[FS] NVMe: no device-untyped (storage disabled)" & ASCII.CR & ASCII.LF);
         return 0;
      end if;

      Off_Frames := (Nvme_BAR0 - Rem_Start) / 16#1000#;

      --  Consume the offset as don't-care 2MiB large pages + a 4K remainder,
      --  same as the NIC MMIO (T580: the NVMe BAR0 sits far into the shared
      --  PCI window, so 4K frames blew the slot window past #7612).
      declare
         Big_Frames   : constant Word := Off_Frames / 512;
         Small_Frames : constant Word := Off_Frames mod 512;
      begin
         if Big_Frames > 0 then
            R := Retype_Object (Dev_UT, Object_LargePage, 21, CNode_Slot, 0, Slot, Big_Frames);
            if R /= 0 then
               Put_String ("[FS] NVMe offset retype FAIL"); Put_Hex (R);
               Put_String (ASCII.CR & ASCII.LF);
               return 1;
            end if;
            Slot := Slot + Big_Frames;
         end if;
         if Small_Frames > 0 then
            R := Retype_Object (Dev_UT, Object_Frame, 12, CNode_Slot, 0, Slot, Small_Frames);
            if R /= 0 then
               Put_String ("[FS] NVMe offset retype FAIL"); Put_Hex (R);
               Put_String (ASCII.CR & ASCII.LF);
               return 1;
            end if;
            Slot := Slot + Small_Frames;
         end if;
      end;

      --  Retype just the Pages (8) BAR0 frames.
      R := Retype_Object (Dev_UT, Object_Frame, 12, CNode_Slot, 0, Slot, Pages);
      if R /= 0 then
         Put_String ("[FS] NVMe retype FAIL"); Put_Hex (R);
         Put_String (ASCII.CR & ASCII.LF);
         return 1;
      end if;

      Next_Free_Slot := Slot + Pages;

      for J in 0 .. Pages - 1 loop
         R := Page_Map (Slot + Word (J), PML4,
                        VAddr + Word (J) * 16#1000#);
         if R /= 0 then
            Put_String ("[FS] NVMe map FAIL"); Put_Hex (R);
            Put_String (ASCII.CR & ASCII.LF);
            return 1;
         end if;
      end loop;

      Nvme_Set_Mmio (VAddr);
      Put_String ("[FS] NVMe BAR0 mapped @0x"); Put_Hex (VAddr);
      Put_String (ASCII.CR & ASCII.LF);
      return 0;
   end Map_Nvme_Into_FS;

   function Launch_FS_Daemon return Word is
      BI : constant BI_Access := Get_BootInfo;
      Min_Size_Bits : constant Word := 20;
      -- 5 untyped needed: EP, TCB, IPC frame, CNode, SC+Reply (Setup_MCS_Thread
      -- retypes SC and Reply from one UT).
      UT_EP, UT_TCB, UT_IPC, UT_CN, UT_SC, UT_REPLY : Cap_Ref := 0;
      UT_ELF : Cap_Ref := 0;   -- H87: RAM untyped for the fs_daemon.elf frames
      FS_Elf_Phys : Word := 0; -- H87: physical base of the fs_daemon.elf (for DMA offset)
      Found : Natural := 0;
      CNode_Slot : constant Cap_Ref := 2;
      ASID_Pool  : constant Cap_Ref := 6;   -- seL4_CapInitThreadASIDPool (shared)
      FS_IPC_VAddr : constant Word := 16#530000#;
      -- H87: fs_daemon.elf is linked at 0x400000; its .bss stack top is fixed.
      FS_Daemon_Stack : constant Word := 16#417048#;
      FS_CSpace_Bits : constant Word := 4;   -- 16 slots
      Root_CNode_Depth : constant Word := 64;
      FS_EP_Cn    : constant Word := 1;
      FS_Reply_Cn : constant Word := 3;
      FS_Ping_Ntfn_Cn : constant Word := 2;  -- C9 heartbeat ping (badged ntfn)
      FS_EP_CPtr    : constant Word := 16#1000_0000_0000_0000#;  -- 1 << 60
      FS_Reply_CPtr : constant Word := 16#3000_0000_0000_0000#;  -- 3 << 60
      R : Word;
      Frame : Word;
      VAddr : Word;
      I : Word;
      Alive : Word;
      Load_Status, Load_Entry : Word := 0;

      function Get_FS_Alive return Word
        with Import, Convention => C, External_Name => "schild_get_fs_alive";
      function Fs_Daemon_Elf_Start return Word
        with Import, Convention => C, External_Name => "schild_fs_daemon_elf_start";
      function Fs_Daemon_Elf_Size return Word
        with Import, Convention => C, External_Name => "schild_fs_daemon_elf_size";
   begin
      -- Block A: find 6 RAM untyped (VSpace + kernel objects).
      -- Range 0x800000.. covers the whole RAM; QEMU ends at 0x20000000 but the
      -- T580 has 32GB, so the old 0x20000000 cap starved the FS daemon of the
      -- 7 small untypeds it needs (null FS endpoint #4179). leftover UT1..UT6
      -- is reused (seL4 keeps remaining memory in the same cap).
      for Idx in 1 .. N_UNTYPED loop
         exit when Found >= 7;
         if BI.all.Untyped_List (Idx).Size_Bits > 0
           and then Word (BI.all.Untyped_List (Idx).Size_Bits) >= Min_Size_Bits
           and then BI.all.Untyped_List (Idx).Is_Device = 0
           and then BI.all.Untyped_List (Idx).PAddr >= 16#800000#
         then
            if UT_EP = 0 then
               UT_EP := BI.all.Untyped_Start + Word (Idx - 1); Found := Found + 1;
            elsif UT_TCB = 0 then
               UT_TCB := BI.all.Untyped_Start + Word (Idx - 1); Found := Found + 1;
            elsif UT_IPC = 0 then
               UT_IPC := BI.all.Untyped_Start + Word (Idx - 1); Found := Found + 1;
            elsif UT_CN = 0 then
               UT_CN := BI.all.Untyped_Start + Word (Idx - 1); Found := Found + 1;
            elsif UT_SC = 0 then
               UT_SC := BI.all.Untyped_Start + Word (Idx - 1); Found := Found + 1;
            elsif UT_REPLY = 0 then
               UT_REPLY := BI.all.Untyped_Start + Word (Idx - 1); Found := Found + 1;
            elsif UT_ELF = 0 then
               UT_ELF := BI.all.Untyped_Start + Word (Idx - 1); Found := Found + 1;
               FS_Elf_Phys := BI.all.Untyped_List (Idx).PAddr;
            end if;
         end if;
      end loop;

      Put_String ("[FS] UT: EP="); Put_Hex (UT_EP);
      Put_String (" TCB="); Put_Hex (UT_TCB);
      Put_String (" IPC="); Put_Hex (UT_IPC);
      Put_String (" CN="); Put_Hex (UT_CN);
      Put_String (" SC="); Put_Hex (UT_SC); Put_String (" RPY="); Put_Hex (UT_REPLY);
      Put_String (" ELF="); Put_Hex (UT_ELF); Put_String (ASCII.CR & ASCII.LF);

      if Found < 7 then
         Put_String ("[FS] FATAL: untyped exhausted" & ASCII.CR & ASCII.LF);
         return 1;
      end if;

      -- Block B: retype objects.
      Put_String ("[FS] retype EP@4140... ");
      R := Retype_Object (UT_EP, Object_Endpoint, 0, CNode_Slot, 0, FS_EP_Slot, 1);
      Put_Hex (R); Put_String (ASCII.CR & ASCII.LF);
      if R /= 0 then return 2; end if;

   --  H88: badged copy of FS endpoint in root CSpace (badge=Role_Root*256+Level_Root=4, R2 root).
   Put_String ("[H88] Mint badged FS_EP @4179... ");
   R := CNode_Mint (CNode_Slot, Root_FS_EP_Badged_Slot, Root_CNode_Depth,
                    CNode_Slot, FS_EP_Slot, Root_CNode_Depth, 16#F#,
                    Role_Root * 256 + Level_Root);
   Put_Hex (R); Put_String (ASCII.CR & ASCII.LF);
   if R /= 0 then return 2; end if;

      Put_String ("[FS] retype TCB@4141... ");
      R := Retype_Object (UT_TCB, Object_TCB, 0, CNode_Slot, 0, FS_TCB_Slot, 1);
      Put_Hex (R); Put_String (ASCII.CR & ASCII.LF);
      if R /= 0 then return 2; end if;

      Put_String ("[FS] retype IPC@4142... ");
      R := Retype_Object (UT_IPC, Object_Frame, 0, CNode_Slot, 0, FS_IPC_Slot, 1);
      Put_Hex (R); Put_String (ASCII.CR & ASCII.LF);
      if R /= 0 then return 2; end if;

      Put_String ("[FS] retype CNode@4143... ");
      R := Retype_Object (UT_CN, Object_CNode, FS_CSpace_Bits, CNode_Slot, 0, FS_CSpace_Slot, 1);
      Put_Hex (R); Put_String (ASCII.CR & ASCII.LF);
      if R /= 0 then return 2; end if;

      -- Block C: VSpace (separate PML4, NetServer pattern).
      Put_String ("[FS] retype PML4@4147... ");
      R := Retype_Object (UT_CN, Object_PML4, 0, CNode_Slot, 0, FS_PML4_Slot, 1);
      Put_Hex (R); Put_String (ASCII.CR & ASCII.LF);
      if R /= 0 then return 2; end if;

      Put_String ("[FS] retype PDPT@4148... ");
      R := Retype_Object (UT_CN, Object_PDPT, 0, CNode_Slot, 0, FS_PDPT_Slot, 1);
      Put_Hex (R); Put_String (ASCII.CR & ASCII.LF);
      if R /= 0 then return 2; end if;

      Put_String ("[FS] retype PD@4149... ");
      R := Retype_Object (UT_CN, Object_PageDirectory, 0, CNode_Slot, 0, FS_PD_Slot, 1);
      Put_Hex (R); Put_String (ASCII.CR & ASCII.LF);
      if R /= 0 then return 2; end if;

      Put_String ("[FS] retype PT_Lo@4150... ");
      R := Retype_Object (UT_CN, Object_PageTable, 0, CNode_Slot, 0, FS_PT_Lo_Slot, 1);
      Put_Hex (R); Put_String (ASCII.CR & ASCII.LF);
      if R /= 0 then return 2; end if;

      R := ASID_Pool_Assign (ASID_Pool, FS_PML4_Slot);
      if R /= 0 then Put_String ("[FS] ASID assign FAIL" & ASCII.CR & ASCII.LF); return 2; end if;

      R := PDPT_Map (FS_PDPT_Slot, FS_PML4_Slot, 0);
      if R /= 0 then Put_String ("[FS] PDPTMap FAIL" & ASCII.CR & ASCII.LF); return 2; end if;
      R := Page_Directory_Map (FS_PD_Slot, FS_PML4_Slot, 0);
      if R /= 0 then Put_String ("[FS] PDMap FAIL" & ASCII.CR & ASCII.LF); return 2; end if;
      R := Page_Table_Map (FS_PT_Lo_Slot, FS_PML4_Slot, 16#400000#);
      if R /= 0 then Put_String ("[FS] PTLoMap FAIL" & ASCII.CR & ASCII.LF); return 2; end if;

      -- H86: the NVMe BAR0 lives at 0x620000, outside the image PT, so the
      -- FS VSpace needs its own page table for the 0x600000 window.
      Put_String ("[FS] retype PT_Mmio@4171... ");
      R := Retype_Object (UT_CN, Object_PageTable, 0, CNode_Slot, 0, FS_PT_Mmio_Slot, 1);
      Put_Hex (R); Put_String (ASCII.CR & ASCII.LF);
      if R /= 0 then return 2; end if;
      R := Page_Table_Map (FS_PT_Mmio_Slot, FS_PML4_Slot, 16#600000#);
      if R /= 0 then Put_String ("[FS] PTMmioMap FAIL" & ASCII.CR & ASCII.LF); return 2; end if;

      -- H87: load the fs_daemon.elf (embedded blob) into the FS VSpace.
      declare
         Root_VSpace : constant Cap_Ref := Get_Root_VSpace;  -- seL4_CapInitThreadVSpace
      begin
         Load_Elf (Fs_Daemon_Elf_Start, Fs_Daemon_Elf_Size,
                   FS_PML4_Slot, Root_VSpace, UT_ELF, CNode_Slot,
                   FS_Image_Frame_Base, 64, Load_Status, Load_Entry);
         if Load_Status /= 0 then
            Put_String ("[FS] Load_Elf FAIL" & ASCII.CR & ASCII.LF);
            return 2;
         end if;
      end;

      -- Map IPC frame @ 0x530000 (above image, above Net's 0x510000, shared @ 0x520000).
      R := Page_Map (FS_IPC_Slot, FS_PML4_Slot, FS_IPC_VAddr);
      if R /= 0 then Put_String ("[FS] IpcMap FAIL" & ASCII.CR & ASCII.LF); return 2; end if;

      -- H86: NVMe ownership moves to the FS daemon.  The MMIO window must be
      -- in its VSpace before Fs_Init runs (op=0 Call below).
      if Map_Nvme_Into_FS (FS_PML4_Slot, FS_Nvme_Frame_Base) /= 0 then
         Put_String ("[FS] NVMe mapping FAILED" & ASCII.CR & ASCII.LF);
         return 3;
      end if;

      -- H92: map the shared DMA frame into the FS VSpace at 0x52A000, so the
      -- Fs_* handlers can exchange name/bytes with the root task through the
      -- same frame NetServer uses (access is serialized by the root task).
      R := CNode_Mint (CNode_Slot, FS_Shared_Frame_Copy_Slot, Root_CNode_Depth,
                       CNode_Slot, Shared_Frame_Slot, Root_CNode_Depth, 16#F#, 0);
      if R /= 0 then Put_String ("[FS] SharedMint FAIL" & ASCII.CR & ASCII.LF); return 2; end if;
      R := Page_Map (FS_Shared_Frame_Copy_Slot, FS_PML4_Slot, 16#52A000#);
      if R /= 0 then Put_String ("[FS] SharedMap FAIL" & ASCII.CR & ASCII.LF); return 2; end if;

      -- Block D: CSpace mints (EP, badged fault, Reply).
      Put_String ("[FS] mint fs_ep... ");
      R := CNode_Mint (FS_CSpace_Slot, FS_EP_Cn, FS_CSpace_Bits,
                       CNode_Slot, FS_EP_Slot, Root_CNode_Depth, 16#F#, 0);
      Put_Hex (R); Put_String (ASCII.CR & ASCII.LF);
      if R /= 0 then return 2; end if;

      Put_String ("[FS] mint badged fault (root@4146)... ");
      R := CNode_Mint (CNode_Slot, FS_Fault_Root_Slot, Root_CNode_Depth,
                       CNode_Slot, Root_Fault_EP_Slot, Root_CNode_Depth, 16#F#, 16#E3#);
      Put_Hex (R); Put_String (ASCII.CR & ASCII.LF);
      if R /= 0 then return 2; end if;

      R := Setup_MCS_Thread (BI.all.SchedControl_Start, UT_SC, UT_REPLY,
                             FS_SC_Slot, FS_Reply_Slot, FS_TCB_Slot,
                             FS_Budget_Us, FS_Period_Us, 4);
      if R /= 0 then Put_String ("[FS] Setup_MCS FAIL" & ASCII.CR & ASCII.LF); return 2; end if;

      Put_String ("[FS] mint reply... ");
      R := CNode_Mint (FS_CSpace_Slot, FS_Reply_Cn, FS_CSpace_Bits,
                       CNode_Slot, FS_Reply_Slot, Root_CNode_Depth, 16#F#, 0);
      Put_Hex (R); Put_String (ASCII.CR & ASCII.LF);
      if R /= 0 then return 2; end if;

      -- C9: badged ping_ntfn (badge=4, domain-id) into the FS CSpace CPtr=2.
      R := CNode_Mint (FS_CSpace_Slot, FS_Ping_Ntfn_Cn, FS_CSpace_Bits,
                       CNode_Slot, FS_Ping_Ntfn_Slot, Root_CNode_Depth, 16#F#, 1);
      Put_Hex (R); Put_String (ASCII.CR & ASCII.LF);
      if R /= 0 then return 2; end if;

      -- Block E: TCB setup + resume.
      R := TCB_Set_Fault_Handler (FS_TCB_Slot, FS_Fault_Root_Slot,
                                   FS_CSpace_Slot, 0, FS_PML4_Slot, 0);
      if R /= 0 then Put_String ("[FS] SetSpace FAIL" & ASCII.CR & ASCII.LF); return 2; end if;

      R := TCB_Set_IPC_Buffer (FS_TCB_Slot, FS_IPC_Slot, FS_IPC_VAddr);
      if R /= 0 then Put_String ("[FS] SetIPCBuffer FAIL" & ASCII.CR & ASCII.LF); return 2; end if;

      R := TCB_Write_Registers (FS_TCB_Slot, Load_Entry, FS_Daemon_Stack);
      if R /= 0 then Put_String ("[FS] WriteRegs FAIL" & ASCII.CR & ASCII.LF); return 2; end if;

      declare
         procedure Set_FS_EP (EP : Word)
           with Import, Convention => C, External_Name => "schild_set_fs_endpoint";
         procedure Set_FS_Reply (Rpl : Word)
           with Import, Convention => C, External_Name => "schild_set_fs_reply";
      begin
         Set_FS_EP (FS_EP_CPtr);
         Set_FS_Reply (FS_Reply_CPtr);
      end;

      R := TCB_Resume (FS_TCB_Slot);
      if R /= 0 then Put_String ("[FS] Resume FAIL" & ASCII.CR & ASCII.LF); return 2; end if;

      -- Block F: blocking IPC Call(init) — same pattern as NetServer. Guarantees
      -- FS daemon gets CPU (Call blocks root task until Reply). If daemon did
      -- not start, Call hangs (diagnostic: no reply, then timeout kill).
      Put_String ("[FS] IPC Call (init)... ");
      R := Call_IPC (FS_EP_Slot, 0, FS_Elf_Phys);
      Put_Hex (R); Put_String (ASCII.CR & ASCII.LF);
      Put_String ("[FS] Reply status: ");
      Put_Hex (Read_IPC_MR0); Put_String (ASCII.CR & ASCII.LF);

      -- Confirm alive flag was set by the daemon (sanity check).
      Alive := Get_FS_Alive;
      Put_String ("[FS] alive flag: "); Put_Hex (Alive); Put_String (ASCII.CR & ASCII.LF);

      if Alive = 16#01# then
         -- H93: remember FS daemon TCB/entry/stack for Health Monitoring, and
         -- record the launch in the two SPARK-proved models (HM + launch).
         FS_TCB_Cap := FS_TCB_Slot;
         FS_Entry    := Load_Entry;
         FS_Stack    := FS_Daemon_Stack;
         Schild_HM_Model.Launch (HM_St, Schild_HM_Model.HM_FS_Daemon);
         Schild_Launch_Model.Launch
           (Launch_St, Schild_Launch_Model.FS_Daemon, Natural (FS_Fault_Root_Slot));
         Put_String ("[FS] daemon: OK" & ASCII.CR & ASCII.LF);

         -- H90-A: switch the FS daemon to a sporadic SC (budget < period) so a
         -- hung NVMe busy-wait poll overruns its budget and raises
         -- seL4_Fault_Timeout (delivered to the shared Timeout_EP).  Init/mount
         -- ran round-robin above; runtime append/write is sporadic.
         Put_String ("[H90-A] FS SC -> sporadic (5000/100000)... ");
         R := SchedControl_ConfigureFlags
           (BI.all.SchedControl_Start, FS_SC_Slot, 5_000, 100_000, 0, 4, 0);
         Put_Hex (R); Put_String (ASCII.CR & ASCII.LF);
         if R /= 0 then return 3; end if;

         return 0;
      else
         Put_String ("[FS] daemon: FAILED (alive != 1)" & ASCII.CR & ASCII.LF);
         return 4;
      end if;
   end Launch_FS_Daemon;

   -- ==========================================================================
   -- R15 Step 4: flooder test client.  A minimal second TCB sharing the root
   -- VSpace (no own VSpace, no fault EP of its own, no SC) — it only blocks on
   -- Recv and, on op=97, floods the passive server's Service_EP.
   -- ==========================================================================
   function Launch_Flooder return Word is
      BI : constant BI_Access := Get_BootInfo;
      UT : Cap_Ref := 0;
      R  : Word;
      function Flooder_Entry return Word
        with Import, Convention => C, External_Name => "schild_flooder_entry_addr", Global => null;
      function Flooder_Stack return Word
        with Import, Convention => C, External_Name => "schild_flooder_stack_addr", Global => null;
   begin
      for I in 1 .. N_UNTYPED loop
         if BI.all.Untyped_List (I).Size_Bits >= 20
           and then BI.all.Untyped_List (I).Is_Device = 0
           and then BI.all.Untyped_List (I).PAddr >= 16#800000#
           and then BI.all.Untyped_List (I).PAddr <  16#20000000#
         then
            UT := BI.all.Untyped_Start + Word (I - 1);
            exit;
         end if;
      end loop;
      if UT = 0 then
         Put_String ("[FLOODER] no RAM untyped" & ASCII.CR & ASCII.LF);
         return 1;
      end if;

      R := Retype_Object (UT, Object_Endpoint, 0, CNode_Slot, 0, Flooder_EP_Slot, 1);
      if R /= 0 then Put_String ("[FLOODER] ep FAIL" & ASCII.CR & ASCII.LF); return 2; end if;
      R := Retype_Object (UT, Object_Reply, 5, CNode_Slot, 0, Flooder_Reply_Slot, 1);
      if R /= 0 then Put_String ("[FLOODER] reply FAIL" & ASCII.CR & ASCII.LF); return 2; end if;
      R := Retype_Object (UT, Object_TCB, 0, CNode_Slot, 0, Flooder_TCB_Slot, 1);
      if R /= 0 then Put_String ("[FLOODER] tcb FAIL" & ASCII.CR & ASCII.LF); return 2; end if;
      R := Retype_Object (UT, Object_Frame, 0, CNode_Slot, 0, Flooder_IPC_Frame_Slot, 1);
      if R /= 0 then Put_String ("[FLOODER] ipc FAIL" & ASCII.CR & ASCII.LF); return 2; end if;
      R := Retype_Object (UT, Object_Frame, 0, CNode_Slot, 0, Flooder_Stack_Frame_Slot, 1);
      if R /= 0 then Put_String ("[FLOODER] stack FAIL" & ASCII.CR & ASCII.LF); return 2; end if;
      R := Retype_Object (UT, Object_CNode, 4, CNode_Slot, 0, Flooder_CSpace_Slot, 1);
      if R /= 0 then Put_String ("[FLOODER] cnode FAIL" & ASCII.CR & ASCII.LF); return 2; end if;

      --  Own CSpace: slot 1 = EP, slot 3 = reply (slot 4 = Service_EP, minted
      --  later by the passive server's Mint_Service_EP_To_Domains).
      R := CNode_Mint (Flooder_CSpace_Slot, 1, 4, CNode_Slot, Flooder_EP_Slot, 64, 16#F#, 0);
      if R /= 0 then Put_String ("[FLOODER] mint ep FAIL" & ASCII.CR & ASCII.LF); return 3; end if;
      R := CNode_Mint (Flooder_CSpace_Slot, 3, 4, CNode_Slot, Flooder_Reply_Slot, 64, 16#F#, 0);
      if R /= 0 then Put_String ("[FLOODER] mint reply FAIL" & ASCII.CR & ASCII.LF); return 3; end if;

      --  MCS scheduling context: without it the flooder TCB is never scheduled.
      R := Retype_Object (UT, Object_SchedContext, 7, CNode_Slot, 0, Flooder_SC_Slot, 1);
      if R /= 0 then Put_String ("[FLOODER] sc FAIL" & ASCII.CR & ASCII.LF); return 3; end if;
      R := SchedControl_ConfigureFlags (BI.all.SchedControl_Start, Flooder_SC_Slot,
                                        500, 10_000, 0, 0, 0);
      if R /= 0 then Put_String ("[FLOODER] cfgflags FAIL" & ASCII.CR & ASCII.LF); return 3; end if;
      R := SchedContext_Bind (Flooder_SC_Slot, Flooder_TCB_Slot);
      if R /= 0 then Put_String ("[FLOODER] scbind FAIL" & ASCII.CR & ASCII.LF); return 3; end if;

      R := Page_Map (Flooder_IPC_Frame_Slot, Get_Root_VSpace, 16#590000#);
      if R /= 0 then Put_String ("[FLOODER] map ipc FAIL" & ASCII.CR & ASCII.LF); return 4; end if;
      R := Page_Map (Flooder_Stack_Frame_Slot, Get_Root_VSpace, 16#591000#);
      if R /= 0 then Put_String ("[FLOODER] map stack FAIL" & ASCII.CR & ASCII.LF); return 4; end if;

      R := TCB_Set_Fault_Handler (Flooder_TCB_Slot, Root_Fault_EP_Slot,
                                   Flooder_CSpace_Slot, 0, Get_Root_VSpace, 0);
      if R /= 0 then Put_String ("[FLOODER] setspace FAIL" & ASCII.CR & ASCII.LF); return 5; end if;
      R := TCB_Set_IPC_Buffer (Flooder_TCB_Slot, Flooder_IPC_Frame_Slot, 16#590000#);
      if R /= 0 then Put_String ("[FLOODER] setipc FAIL" & ASCII.CR & ASCII.LF); return 6; end if;
      R := TCB_Write_Registers (Flooder_TCB_Slot, Flooder_Entry, Flooder_Stack);
      if R /= 0 then Put_String ("[FLOODER] writeregs FAIL" & ASCII.CR & ASCII.LF); return 7; end if;
      R := TCB_Resume (Flooder_TCB_Slot);
      if R /= 0 then Put_String ("[FLOODER] resume FAIL" & ASCII.CR & ASCII.LF); return 8; end if;
      Yield;
      Put_String ("[FLOODER] launched" & ASCII.CR & ASCII.LF);
      return 0;
   end Launch_Flooder;

end Schild_Sel4_Syscall;
