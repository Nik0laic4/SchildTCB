-- Copyright (C) 2026 Aleksandr Irganov
-- SPDX-License-Identifier: GPL-2.0-only

-- =============================================================================
-- Schild TCB — seL4 syscall bindings for Ada/SPARK (x86_64, CONFIG_SYSCALL)
--
-- CONTRACT BOUNDARY (W4): the *specification* is SPARK_Mode => On, so its types
-- (Word, Cap_Ref, HM_Domain) and operations are SPARK-visible with contracts
-- (Global => null, Pre on slot-validity).  The *body* stays SPARK_Mode => Off —
-- it is the seL4 mechanism (retype / map / MMIO / MSI / TCB*), which is trusted
-- axiomatic behavior, not proved.  Policy lives in the On packages
-- (Schild_Launch_Model, Schild_HM_Model); this package is the mechanism seam.
-- =============================================================================

with Interfaces; use Interfaces;
with System;

package Schild_Sel4_Syscall
  with SPARK_Mode => On
is
   pragma Elaborate_Body;  -- body (Cycles_Per_Us_Stored) initializes before the main

   -- seL4 word types (64-bit on x86_64)
   subtype Word is Unsigned_64;
   subtype Cap_Ref is Word;
   subtype Message_Info is Word;

   -- ========================================================================
   --  Root-task CSpace slot map
   --
   --  The root CNode is 2^19 slots (524288).  The boot-time untyped-cap region
   --  occupies slots [Untyped_Start .. Untyped_End); with the 32 GB T580 and
   --  CONFIG_MAX_NUM_BOOTINFO_UNTYPED_CAPS=500 that region ends at ~577 (the
   --  measured Untyped_Start on this build is 77).  Every dynamically-created
   --  object (endpoints, TCBs, frames, VSpace structures, frame regions) is
   --  placed at a slot >= Slot_Base so it can never collide with the untyped
   --  region, no matter how fragmented the platform memory map is.
   -- ========================================================================
   Slot_Base : constant Cap_Ref := 4096;

   -- MLS server (Stage 7.7)
   MLS_EP_Slot         : constant Cap_Ref := Slot_Base + 0;   -- 4096
   MLS_Fault_Slot      : constant Cap_Ref := Slot_Base + 1;   -- 4097
   MLS_TCB_Slot        : constant Cap_Ref := Slot_Base + 2;   -- 4098
   MLS_IPC_Frame_Slot  : constant Cap_Ref := Slot_Base + 3;   -- 4099
   MLS_SC_Slot         : constant Cap_Ref := Slot_Base + 4;   -- 4100
   MLS_Reply_Slot      : constant Cap_Ref := Slot_Base + 5;   -- 4101

   -- NetServer (Stage 8.1/8.2)
   Net_EP_Slot         : constant Cap_Ref := Slot_Base + 6;   -- 4102
   Net_TCB_Slot        : constant Cap_Ref := Slot_Base + 7;   -- 4103
   Net_IPC_Slot        : constant Cap_Ref := Slot_Base + 8;   -- 4104
   Net_CSpace_Slot     : constant Cap_Ref := Slot_Base + 9;   -- 4105
   Net_PML4_Slot       : constant Cap_Ref := Slot_Base + 10;  -- 4106
   Net_PDPT_Slot       : constant Cap_Ref := Slot_Base + 11;  -- 4107
   Net_PD_Slot         : constant Cap_Ref := Slot_Base + 12;  -- 4108
   Net_PT_Lo_Slot      : constant Cap_Ref := Slot_Base + 13;  -- 4109
   Net_PT_Mmio_Slot    : constant Cap_Ref := Slot_Base + 14;  -- 4110
   Net_SC_Slot         : constant Cap_Ref := Slot_Base + 15;  -- 4111
   Net_Reply_Slot      : constant Cap_Ref := Slot_Base + 16;  -- 4112
   Net_Fault_Root_Slot : constant Cap_Ref := Slot_Base + 17;  -- 4113

   -- Root task fault handler + IRQ (Stage 6 / 8.3)
   Root_Fault_EP_Slot  : constant Cap_Ref := Slot_Base + 18;  -- 4114
   Timeout_EP_Slot     : constant Cap_Ref := Slot_Base + 19;  -- 4115
   IRQ_Ntfn_Slot       : constant Cap_Ref := Slot_Base + 20;  -- 4116
   IRQ_Handler_Slot    : constant Cap_Ref := Slot_Base + 21;  -- 4117
   IRQ_Ntfn_Badged_Slot : constant Cap_Ref := Slot_Base + 22; -- 4118

   -- Passive server (Stage 8.5): Service_EP + Reply + IRQ scheduling context,
   -- retyped from the tail non-device untyped at the start of the passive loop.
   -- Static slots (not BI.Empty_Start-derived) so their >0 Pre is provable.
   Service_EP_Slot : constant Cap_Ref := Slot_Base + 2048;  -- 6144
   Reply_Obj_Slot  : constant Cap_Ref := Slot_Base + 2049;  -- 6145
   IRQ_SC_Slot     : constant Cap_Ref := Slot_Base + 2050;  -- 6146
   -- R15 Step 1: slot where the PIT IOPort cap (0x40..0x43) is issued.
   PIT_IOPort_Slot : constant Cap_Ref := Slot_Base + 2051;  -- 6147
   -- R15 Step 4: flooder test client (second TCB in the root VSpace).
   Flooder_EP_Slot       : constant Cap_Ref := Slot_Base + 2052;  -- 6148
   Flooder_TCB_Slot      : constant Cap_Ref := Slot_Base + 2053;  -- 6149
   Flooder_IPC_Frame_Slot : constant Cap_Ref := Slot_Base + 2054; -- 6150
   Flooder_Reply_Slot    : constant Cap_Ref := Slot_Base + 2055; -- 6151
   Flooder_CSpace_Slot   : constant Cap_Ref := Slot_Base + 2056; -- 6152
   Flooder_Stack_Frame_Slot : constant Cap_Ref := Slot_Base + 2057; -- 6153
   Flooder_SC_Slot       : constant Cap_Ref := Slot_Base + 2058; -- 6154
     Timer_IRQ_Handler_Slot : constant Cap_Ref := Slot_Base + 2059; -- 6155
     Ntfn_Timer_Badged_Slot : constant Cap_Ref := Slot_Base + 2060; -- 6156
     Drop_Reply_Obj_Slot    : constant Cap_Ref := Slot_Base + 2061; -- 6157

   -- Config Daemon (R3)
   Config_EP_Slot      : constant Cap_Ref := Slot_Base + 23;  -- 4119
   Config_Fault_Slot   : constant Cap_Ref := Slot_Base + 24;  -- 4120
   Config_TCB_Slot     : constant Cap_Ref := Slot_Base + 25;  -- 4121
   Config_IPC_Frame_Slot : constant Cap_Ref := Slot_Base + 26; -- 4122
   Config_SC_Slot      : constant Cap_Ref := Slot_Base + 27;  -- 4123
   Config_Reply_Slot   : constant Cap_Ref := Slot_Base + 28;  -- 4124

   -- H112: own CSpace for MLS/Config (was root CNode=2). A compromised
   -- MLS/Config could Signal IRQ_Ntfn/Timeout_EP/Root_Fault_EP in the root
   -- CSpace; the own CNode holds only the minimal caps.
   MLS_CSpace_Slot     : constant Cap_Ref := Slot_Base + 32;  -- 4128
   Config_CSpace_Slot  : constant Cap_Ref := Slot_Base + 33;  -- 4129

   -- Shared DMA frame (Stage 8.4)
   Shared_Frame_Slot      : constant Cap_Ref := Slot_Base + 29; -- 4125
   Shared_Frame_Copy_Slot : constant Cap_Ref := Slot_Base + 30; -- 4126

   -- W2: ECAM (MMCONFIG) window frames — 64 x 2 MiB large pages (128 MiB,
   -- bus 0..0x7F; T580 NVMe sits on bus 0x6C behind root port 1d.0).
   Ecam_Frame_Slot        : constant Cap_Ref := Slot_Base + 31; -- 4127
   -- W2: NVMe BAR0 frames retyped early (T580: NVMe sits in the same
   -- device-untyped as the NIC, BEFORE the NIC BAR0).
   Nvme_Frame_Slot        : constant Cap_Ref := Slot_Base + 93; -- 4189
   Ecam_Frames_Base       : constant Cap_Ref := Slot_Base + 8192; -- 12288

   -- R4 per-level MLS rings: frames/mints (20 slots, 4130..4149)
   MLS_Rings_Data_Base      : constant Cap_Ref := Slot_Base + 34; -- 4130
   MLS_Rings_Head_Base      : constant Cap_Ref := Slot_Base + 39; -- 4135
   MLS_Rings_Data_Mint_Base : constant Cap_Ref := Slot_Base + 44; -- 4140
   MLS_Rings_Head_Mint_Base : constant Cap_Ref := Slot_Base + 49; -- 4145

   -- Large frame regions (image frames + MMIO frames).
   Image_Frame_Base : constant Cap_Ref := Slot_Base + 128;  -- 4224
   MMIO_Frame_Base  : constant Cap_Ref := Slot_Base + 512;  -- 4608


   -- ========================================================================
   --  Basic Syscalls
   -- ========================================================================

   procedure Yield
     with Import, Convention => C, External_Name => "schild_sel4_yield",
          Global => null,
          Always_Terminates;

   -- Blocking receive WITHOUT a reply object (MCS SysWait).  Used by the root
   -- task to receive faults on the fault endpoint (faults are plain Sends).
   function Wait (Src : Cap_Ref) return Word
     with Import, Convention => C, External_Name => "schild_sel4_wait",
          Global => null,
          Pre => Src > 0;

   -- Non-blocking receive WITHOUT a reply object (MCS SysNBWait).  Used by the
   -- root task to poll the e1000e IRQ notification.  badge=0 => nothing pending.
   function NBWait (Src : Cap_Ref) return Word
     with Import, Convention => C, External_Name => "schild_sel4_nbwait",
          Global => null,
          Pre => Src > 0;

   -- Blocking receive WITH a reply object (MCS SysRecv).  The kernel stores the
   -- caller's reply capability into Reply.  Passive-server drop path: Recv
   -- overwrites Reply with the next call, leaving the flooding client blocked.
   function Recv (Src : Cap_Ref; Reply : Cap_Ref) return Word
     with Import, Convention => C, External_Name => "schild_sel4_recv",
          Global => null,
          Pre => Src > 0 and Reply > 0;

   -- Reply to the caller, then block on the next receive in one syscall (MCS
   -- SysReplyRecv).  The reply MRs travel in schild_reply_mr; on the recv phase
   -- the next sender's badge/info/MRs are captured like Recv.
   function ReplyRecv (Src : Cap_Ref; Info : Word; Reply : Cap_Ref) return Word
     with Import, Convention => C, External_Name => "schild_sel4_replyrecv",
          Global => null,
          Pre => Src > 0 and Reply > 0;

   -- Send a 0-length message (seL4_Signal) to a notification — the C9 heartbeat
   -- ping. Dest is the badged ping_ntfn cap in the daemon's CSpace.
   function Send (Dest : Cap_Ref) return Word
     with Import, Convention => C, External_Name => "schild_sel4_send",
          Global => null,
          Pre => Dest > 0;

   procedure Debug_Put_Char (C : Unsigned_32)
     with Import, Convention => C, External_Name => "schild_sel4_debug_putchar",
          Global => null;

   procedure Put_String (S : String)
     with Global => null;

   procedure Pause
     with Import, Convention => C, External_Name => "schild_pause",
          Global => null;

   procedure Fault_Guard
     with Global => null;

   -- Health Monitoring domains (ARINC 653 "fault -> action").
   type HM_Domain is (HM_NetServer, HM_MLS, HM_Config_Daemon, HM_FS_Daemon);

   -- Restart the given faulted domain (TCBWriteRegisters + TCBResume).
   procedure Health_Monitor (Domain : HM_Domain)
     with Global => null;

   -- ========================================================================
   --  Object Creation & Configuration
   -- ========================================================================

   -- seL4 object types (MCS `api_object` enum). SchedContext/Reply are MCS-only;
   -- the arch types (PDPT/PML4/Frame/PT/PD) are shifted +2 relative to non-MCS.
   -- Exposed here so the ELF loader (Schild_Elf_Loader) can name object types.
   Object_TCB           : constant Word := 1;
   Object_Endpoint      : constant Word := 2;
   Object_Notification  : constant Word := 3;
   Object_CNode         : constant Word := 4;
   Object_SchedContext  : constant Word := 5;   -- MCS
   Object_Reply         : constant Word := 6;   -- MCS
   Object_PDPT          : constant Word := 7;
   Object_PML4          : constant Word := 8;
   Object_Frame         : constant Word := 10;  -- 4K frame (9 = huge page)
   Object_LargePage     : constant Word := 11;  -- 2 MiB large page (seL4_X86_LargePageObject)
   Object_PageTable     : constant Word := 12;
   Object_PageDirectory : constant Word := 13;

   function TCB_Set_Fault_Handler
     (TCB_Cap      : Cap_Ref;
      Fault_EP     : Cap_Ref;
      CSpace_Root  : Cap_Ref;
      CSpace_Data  : Word;
      VSpace_Root  : Cap_Ref;
      VSpace_Data  : Word) return Word
     with Import, Convention => C, External_Name => "schild_sel4_tcb_set_fault_handler",
          Global => null,
          Pre => TCB_Cap > 0 and CSpace_Root > 0 and VSpace_Root > 0;

   function Init_Fault_Handler return Word
     with Global => null;

   -- C9 heartbeat: retype the ping notification + MLS/Config badged copies.
   function Init_Heartbeat return Word
     with Global => null;

   -- C9 HPET calibration. Map_Hpet maps the HPET frame at 0x07F00000;
   -- Calibrate_Cycles_Per_Us measures cycles/us (fallback 2500). The result
   -- is stored in a package-level variable read by Get_Cycles_Per_Us.
    function Map_Hpet return Word
      with Global => null;
    function Map_Lapic return Word
      with Global => null;
   Cycles_Per_Us_Stored : Word := 2500;  -- calibrated cycles/us (spec-visible)
   procedure Calibrate_Cycles_Per_Us (Cpu_Us : out Word)
     with Global => (In_Out => Cycles_Per_Us_Stored);
   function Get_Cycles_Per_Us return Word
     with Global => (Input => Cycles_Per_Us_Stored);

   function Retype_Object
     (Untyped_Cap : Cap_Ref;
      Object_Type : Word;
      Size_Bits   : Word;
      Root_CNode  : Cap_Ref;
      Node_Depth  : Word;
      Dest_Slot   : Cap_Ref;
      Num_Objects : Word) return Word
     with Import, Convention => C, External_Name => "schild_sel4_retype_object",
          Global => null,
          Pre => Untyped_Cap > 0 and Root_CNode > 0 and Num_Objects > 0;

   function CNode_Mint
     (Dest_CNode : Cap_Ref;
      Dest_Index : Word;
      Dest_Depth : Word;
      Src_CNode  : Cap_Ref;
      Src_Index  : Word;
      Src_Depth  : Word;
      Rights     : Word;
      Badge      : Word) return Word
     with Import, Convention => C, External_Name => "schild_sel4_cnode_mint",
          Global => null,
          Pre => Dest_CNode > 0 and Src_CNode > 0;

   -- R15 Step 1: IOPort for the PIT (bus-level I/O port control, no direct outb).
   function IOPort_Control_Issue
     (IOPort_Control : Cap_Ref;
      First_Port     : Word;
      Last_Port      : Word;
      Root_CNode     : Cap_Ref;
      Index          : Word;
      Depth          : Word) return Word
     with Import, Convention => C, External_Name => "schild_sel4_ioport_control_issue",
          Global => null,
          Pre => IOPort_Control > 0 and Root_CNode > 0;

    function IOPort_Out8
      (IOPort_Cap : Cap_Ref;
       Port       : Word;
       Data       : Word) return Word
      with Import, Convention => C, External_Name => "schild_sel4_ioport_out8",
           Global => null,
           Pre => IOPort_Cap > 0;

   -- W2: 32-bit I/O-port access for the legacy PCI Configuration Space
   -- (0xCF8 address / 0xCFC data), used to discover the NIC BAR0 when ECAM
   -- (MMCONFIG) is unavailable (QEMU i440FX).
   function IOPort_Out32
     (IOPort_Cap : Cap_Ref;
      Port       : Word;
      Data       : Word) return Word
     with Import, Convention => C, External_Name => "schild_sel4_ioport_out32",
          Global => null,
          Pre => IOPort_Cap > 0;

   function IOPort_In32
     (IOPort_Cap : Cap_Ref;
      Port       : Word) return Word
     with Import, Convention => C, External_Name => "schild_sel4_ioport_in32",
          Global => null,
          Pre => IOPort_Cap > 0;

   function CNode_Delete
     (CNode : Cap_Ref;
      Index : Word;
      Depth : Word) return Word
     with Import, Convention => C, External_Name => "schild_sel4_cnode_delete",
          Global => null,
          Pre => CNode > 0;

   function Program_PIT
     (IOPort_Control : Cap_Ref;
      IOPort_Slot    : Cap_Ref;
      CNode          : Cap_Ref) return Word
     with Import, Convention => C, External_Name => "schild_sel4_program_pit",
          Global => null,
          Pre => IOPort_Control > 0 and IOPort_Slot > 0 and CNode > 0;

   function TCB_Resume (TCB_Cap : Cap_Ref) return Word
     with Import, Convention => C, External_Name => "schild_sel4_tcb_resume",
          Global => null,
          Pre => TCB_Cap > 0;

   function ASID_Pool_Assign
     (Pool   : Cap_Ref;
      VSpace : Cap_Ref) return Word
     with Import, Convention => C, External_Name => "schild_sel4_x86_asid_pool_assign",
          Global => null,
          Pre => Pool > 0 and VSpace > 0;

   function PDPT_Map
     (PDPT_Cap   : Cap_Ref;
      VSpace_Cap : Cap_Ref;
      VAddr      : Word) return Word
     with Import, Convention => C, External_Name => "schild_sel4_x86_pdpt_map",
          Global => null,
          Pre => PDPT_Cap > 0 and VSpace_Cap > 0;

   function Page_Directory_Map
     (PD_Cap     : Cap_Ref;
      VSpace_Cap : Cap_Ref;
      VAddr      : Word) return Word
     with Import, Convention => C, External_Name => "schild_sel4_x86_page_directory_map",
          Global => null,
          Pre => PD_Cap > 0 and VSpace_Cap > 0;

   function TCB_Write_Registers
     (TCB_Cap : Cap_Ref;
      RIP_Addr : Word;
      RSP_Addr : Word) return Word
     with Import, Convention => C, External_Name => "schild_sel4_tcb_write_registers",
          Global => null,
          Pre => TCB_Cap > 0 and RIP_Addr /= 0 and RSP_Addr /= 0;

   -- ========================================================================
   --  IPC Operations
   -- ========================================================================

   function Call_IPC (Dest : Cap_Ref; MR0 : Word; MR1 : Word) return Word
     with Import, Convention => C, External_Name => "schild_sel4_call",
          Global => null,
          Pre => Dest > 0;

   -- Call with four message registers (FS IPC contract: MR[0]=op, MR[1..3]=args).
   function Call_IPC4 (Dest : Cap_Ref; MR0 : Word; MR1 : Word; MR2 : Word;
                       MR3 : Word) return Word
     with Import, Convention => C, External_Name => "schild_sel4_call4",
          Global => null,
          Pre => Dest > 0;

   function Read_IPC_MR0 return Word
     with Import, Convention => C, External_Name => "schild_read_ipc_mr0",
          Global => null;

   -- Read recv MR[0] captured by Wait/Recv (timeout-fault SC badge).
   function Read_Recv_MR0 return Word
     with Import, Convention => C, External_Name => "schild_read_recv_mr0",
          Global => null;

   -- ========================================================================
   --  Memory Management
   -- ========================================================================

   function Page_Map
     (Page_Cap   : Cap_Ref;
      VSpace_Cap : Cap_Ref;
      VAddr      : Word) return Word
     with Import, Convention => C, External_Name => "schild_sel4_x86_page_map",
          Global => null,
          Pre => Page_Cap > 0 and VSpace_Cap > 0
                 and (VAddr mod 4096) = 0;

   -- Map a 4K frame into a VSpace with explicit VM rights (3=RW, 1=RO).
   -- R4 directional mapping: the producer page is RW, the consumer page RO.
   function Page_Map_Rights
     (Page_Cap   : Cap_Ref;
      VSpace_Cap : Cap_Ref;
      VAddr      : Word;
      Rights     : Word) return Word
     with Import, Convention => C, External_Name => "schild_sel4_x86_page_map_rights",
          Global => null,
          Pre => Page_Cap > 0 and VSpace_Cap > 0
                 and (VAddr mod 4096) = 0;

   function Page_Table_Map
     (PT_Cap     : Cap_Ref;
      VSpace_Cap : Cap_Ref;
      VAddr      : Word) return Word
     with Import, Convention => C, External_Name => "schild_sel4_x86_page_table_map",
          Global => null,
          Pre => PT_Cap > 0 and VSpace_Cap > 0
                 and (VAddr mod 4096) = 0;

   function Page_Get_Address
     (Page_Cap : Cap_Ref) return Word
     with Import, Convention => C, External_Name => "schild_sel4_x86_page_get_address",
          Global => null,
          Pre => Page_Cap > 0;

   procedure Set_DMA_Offset (Offset : Word)
     with Import, Convention => C, External_Name => "schild_set_dma_offset",
          Global => null;

   --  Physical base of the NetServer's dedicated DMA window (9 x 4K @ 0x520000),
   --  chosen by Map_NetServer_VSpace via Page_Get_Address.  Spec-visible so the
   --  main program's flow analysis sees it initialized (the package body is
   --  SPARK_Mode => Off).
   Net_DMA_Phys : Word := 0;
   function Get_Net_DMA_Phys return Word
     with Global => (Input => Net_DMA_Phys);

   -- Compute the virtual->physical offset of the root task image and install
   -- it for the DMA helpers (schild_dma_phys).  Returns 0 on success.
   function Init_NetServer_DMA return Word
     with Global => null;

   -- Launch the NetServer process (net_ep endpoint + TCB + IPC buffer), then
   -- run an IPC test (Call op=init -> Reply status).  Returns 0 on success.
   function Launch_NetServer return Word
     with Global => null;

   function TCB_Set_IPC_Buffer
     (TCB_Cap  : Cap_Ref;
      Buf_Cap  : Cap_Ref;
      Buf_Addr : Word) return Word
     with Import, Convention => C, External_Name => "schild_sel4_tcb_set_ipc_buffer",
          Global => null,
          Pre => TCB_Cap > 0 and Buf_Cap > 0;

   -- ========================================================================
   --  MCS scheduling contexts (SchedControl / SchedContext)
   -- ========================================================================

   -- Populate a scheduling context with a CPU budget (budget/period in us;
   -- budget = period yields a round-robin context).
   function SchedControl_ConfigureFlags
     (SchedControl  : Cap_Ref;
      SchedContext  : Cap_Ref;
      Budget        : Word;
      Period        : Word;
      Extra_Refills : Word;
      Badge         : Word;
      Flags         : Word) return Word
     with Import, Convention => C, External_Name => "schild_sel4_schedcontrol_configureflags",
          Global => null,
          Pre => SchedControl > 0 and SchedContext > 0;

   -- Bind a TCB to a (already configured) scheduling context.
   function SchedContext_Bind (SchedContext : Cap_Ref; TCB_Cap : Cap_Ref)
                               return Word
     with Import, Convention => C, External_Name => "schild_sel4_schedcontext_bind",
          Global => null,
          Pre => SchedContext > 0 and TCB_Cap > 0;

   -- Unbind the scheduling context from whatever it is bound to (the last
   -- active step before the root task goes passive).  No args.
   function SchedContext_Unbind (SchedContext : Cap_Ref) return Word
     with Import, Convention => C, External_Name => "schild_sel4_schedcontext_unbind",
          Global => null,
          Pre => SchedContext > 0;

   -- Bind a notification to the TCB (bound notification): a signal on it wakes
   -- the thread while it blocks on an endpoint (passive-server IRQ path).
   function TCB_Bind_Notification (TCB_Cap : Cap_Ref; Notification : Cap_Ref)
                                   return Word
      with Import, Convention => C, External_Name => "schild_sel4_tcb_bind_notification",
           Global => null,
           Pre => TCB_Cap > 0 and Notification > 0;

   -- Change a TCB's priority (MCS).  authority = TCB cap used for the MCP check;
   -- pass seL4_CapInitThreadTCB (=1, MCP 255) to raise a child above the default 0.
   function TCB_Set_Priority (TCB_Cap : Cap_Ref; Authority : Cap_Ref; Priority : Word)
                              return Word
     with Import, Convention => C, External_Name => "schild_sel4_tcb_set_priority",
          Global => null,
          Pre => TCB_Cap > 0 and Authority > 0;

   -- Set the endpoint that receives timeout faults when the thread's SC budget
   -- is exhausted (sporadic, budget < period).  MCS only.
   function TCB_Set_Timeout_Endpoint (TCB_Cap : Cap_Ref; Timeout_EP : Cap_Ref)
                                      return Word
     with Import, Convention => C, External_Name => "schild_sel4_tcb_set_timeout_endpoint",
          Global => null,
          Pre => TCB_Cap > 0 and Timeout_EP > 0;

   -- ========================================================================
   --  High-Level Operations
   -- ========================================================================

   function Launch_MLS_Server return Word
     with Global => null;

   -- Create a dedicated VSpace (PML4) for NetServer and map its image, IPC
   -- buffer and e1000e BAR0 MMIO (128 KB) into it.  Returns the new VSpace
   -- cap slot on success, 0 on error.
   function Map_NetServer_VSpace return Word
     with Global => null;

   -- ========================================================================
   --  IRQ Operations (Stage 8.3: e1000e interrupt-driven RX)
   -- ========================================================================

   function IRQ_Control_Get_IOAPIC
     (IRQ_Control : Cap_Ref;
      Index       : Word;
      Depth       : Word;
      IOAPIC      : Word;
      Pin         : Word;
      Level       : Word;
      Polarity    : Word;
      IRQ         : Word;
      Root_CNode  : Cap_Ref) return Word
     with Import, Convention => C, External_Name => "schild_sel4_irq_control_get_ioapic",
          Global => null,
          Pre => IRQ_Control > 0 and Root_CNode > 0;
   function IRQ_Control_Get_MSI
     (IRQ_Control : Cap_Ref;
      Index       : Word;
      Depth       : Word;
      PCI_Bus     : Word;
      PCI_Dev     : Word;
      PCI_Func    : Word;
      Handle      : Word;
      IRQ         : Word;
      Root_CNode  : Cap_Ref) return Word
     with Import, Convention => C, External_Name => "schild_sel4_irq_control_get_msi",
          Global => null,
          Pre => IRQ_Control > 0 and Root_CNode > 0;

   function IRQ_Handler_Set_Notification
     (IRQ_Handler : Cap_Ref;
      Ntfn        : Cap_Ref) return Word
     with Import, Convention => C, External_Name => "schild_sel4_irq_handler_set_notification",
          Global => null,
          Pre => IRQ_Handler > 0 and Ntfn > 0;

   function IRQ_Handler_Ack (IRQ_Handler : Cap_Ref) return Word
     with Import, Convention => C, External_Name => "schild_sel4_irq_handler_ack",
          Global => null,
          Pre => IRQ_Handler > 0;

   -- Wire the e1000e IRQ to a (badged) Notification: retype a notification,
   -- mint a badged copy, create an IRQHandler and bind it.  Returns 0 on
   -- success.  Slots used: 503 (notification), 504 (IRQHandler), 505 (badged).
   function Init_NetServer_IRQ return Word
     with Global => null;

   --  Read back and print the I219 PCI MSI capability (address / data / enable
   --  / PCI Command / Status) so the IRQ wiring can be verified on the
   --  framebuffer at the END of boot (Stage 8.3's print scrolls off the top).
   procedure Dump_Net_Msi
     with Global => null;

   -- ========================================================================
   --  Shared DMA frame (Stage 8.4: large-frame transfer, no MR limit)
   -- ========================================================================

   -- Copy Len bytes from Src into the shared frame at 0x520000.
   procedure Shared_Copy_To (Src : System.Address; Len : Unsigned_32)
     with Import, Convention => C, External_Name => "schild_shared_copy_to",
          Global => null;

   -- R23: SPARK-friendly single-byte write to the shared frame (the Ada root
   -- task cannot use 'Address, so it writes names one byte at a time).
   procedure Shared_Put_Byte (Offset : Unsigned_32; Value : Unsigned_8)
     with Import, Convention => C, External_Name => "schild_shared_put_byte",
          Global => null,
          Always_Terminates;

   -- Read the secondary reply word (reply MR[1]) captured by Call_IPC.
   function Read_IPC_MR1 return Word
     with Import, Convention => C, External_Name => "schild_read_ipc_mr1",
          Global => null;

   -- Retype a 4KB frame, map it into BOTH the Root VSpace and the NetServer
   -- VSpace at 0x52A000 (shared).  Returns 0 on success.
   function Init_NetServer_Shared_Frame return Word
     with Global => null;

   -- Stage 8.4 demo: place a 64-byte test frame (first byte 0x5A) in the shared
   -- DMA frame, TX via op=2, and echo-verify the first byte.  Mechanism (uses
   -- 'Address + DMA), so its body is SPARK_Mode => Off; the Global contract makes
   -- it callable from the On driver.
   function Demo_Shared_Frame return Word
     with Global => null;

   -- R4: retype + mint + map 5 per-level MLS SPSC rings (10 frames) with
   -- directional (RO/RW) VM rights.  Returns 0 on success.
   function Init_Mls_Rings return Word
     with Global => null;

   -- R3: launch the isolated Config Daemon process (own fault domain).
   function Launch_Config_Daemon return Word
     with Global => null;

   -- Audit H65/H86 Stage 1: FS daemon (SchildFS + NVMe) in Ring 3.
   -- Own CSpace/TCB/endpoint/SC/Reply, separate PML4 (NetServer pattern).
   -- Slots +64..+75: above the MLS ring objects (+34..+53), so a future daemon
   -- cannot repeat the v0.19 collision (`Slot #4140 non-empty`).
   FS_EP_Slot          : constant Cap_Ref := Slot_Base + 64;  -- 4160
   FS_TCB_Slot         : constant Cap_Ref := Slot_Base + 65;  -- 4161
   FS_IPC_Slot         : constant Cap_Ref := Slot_Base + 66;  -- 4162
   FS_CSpace_Slot      : constant Cap_Ref := Slot_Base + 67;  -- 4163
   FS_SC_Slot          : constant Cap_Ref := Slot_Base + 68;  -- 4164
   FS_Reply_Slot       : constant Cap_Ref := Slot_Base + 69;  -- 4165
   FS_Fault_Root_Slot  : constant Cap_Ref := Slot_Base + 70;  -- 4166
   FS_PML4_Slot        : constant Cap_Ref := Slot_Base + 71;  -- 4167
   FS_PDPT_Slot        : constant Cap_Ref := Slot_Base + 72;  -- 4168
   FS_PD_Slot          : constant Cap_Ref := Slot_Base + 73;  -- 4169
   FS_PT_Lo_Slot       : constant Cap_Ref := Slot_Base + 74;  -- 4170
   -- H86: PT for the MMIO window at 0x600000 (NVMe BAR0 @ 0x620000).
   FS_PT_Mmio_Slot     : constant Cap_Ref := Slot_Base + 75;  -- 4171
   -- H92: third copy of the shared DMA frame, mapped into the FS VSpace @
   -- 0x52A000 so Fs_Open/Read/Write/Append can exchange name/bytes with the
   -- root task.  Access is serialized by the single-threaded root task, so the
   -- three VSpaces never touch the frame concurrently.
   FS_Shared_Frame_Copy_Slot : constant Cap_Ref := Slot_Base + 76;  -- 4172
   -- FS image frames live above the Net image (Net starts +128). The image grew
   -- to ~131 frames with the mls blob (and will grow more with config/netserver
   -- blobs), so +256 collided with the Net image minting (slot 4352 non-empty).
   -- +384 = 4480 leaves room for the image while staying under MMIO (+512).
   FS_Image_Frame_Base : constant Cap_Ref := Slot_Base + 384;  -- 4480
   -- H86: fallback base for the NVMe BAR0 frame caps in the FS daemon VSpace.
   -- In practice the root task continues from the dynamic Next_Free_Slot above
   -- the NIC MMIO frames: the BAR0 can sit hundreds of frames into the shared
   -- device-untyped, so a fixed window between +256 and +512 is too small.
   FS_Nvme_Frame_Base  : constant Cap_Ref := Slot_Base + 1024;  -- fallback


   --  H88: MLS IPC enforcement — role/level for endpoint badges.
   --  Badge = (role << 8) | level. Role_Root=0 triggers R2 bypass
   --  in Authorize_IPC_Levels (root task orchestrator).
   Role_Root    : constant Word := 0;
   Role_MLS     : constant Word := 1;
   Role_Audit   : constant Word := 2;
   Role_FS      : constant Word := 3;
   Role_Config  : constant Word := 4;
   Role_Net     : constant Word := 5;

   Level_Root   : constant Word := 4;   -- Top_Secret (TCB orchestrator)
   Level_MLS    : constant Word := 4;   -- Top_Secret (policy oracle)
   Level_Audit  : constant Word := 4;   -- Top_Secret (audit sink)
   Level_FS     : constant Word := 4;   -- Top_Secret (audit.log)
   Level_Config : constant Word := 3;   -- Secret
   Level_Net    : constant Word := 1;   -- Internal

   --  H88: badged copies of daemon endpoints in the root CSpace, so
   --  Call_IPC carries (role << 8) | level to the receiver. The original
   --  endpoints (unbadged) remain in the daemon CSpace.
   Root_MLS_EP_Badged_Slot    : constant Cap_Ref := Slot_Base + 80;  -- 4176
   Root_Net_EP_Badged_Slot    : constant Cap_Ref := Slot_Base + 81;  -- 4177
   Root_Config_EP_Badged_Slot : constant Cap_Ref := Slot_Base + 82;  -- 4178
   Root_FS_EP_Badged_Slot     : constant Cap_Ref := Slot_Base + 83;  -- 4179

   -- C9 heartbeat ping notifications: one object PER domain (avoids the seL4
   -- notification badge-OR demux trap). Net/FS mint a badged copy (badge=1)
   -- into their own CSpace CPtr=2; MLS/Config run in the root CNode so they
   -- get a badged copy (badge=1) at the slots below.
   Net_Ping_Ntfn_Slot         : constant Cap_Ref := Slot_Base + 77;  -- 4173
   MLS_Ping_Ntfn_Slot         : constant Cap_Ref := Slot_Base + 78;  -- 4174
   Config_Ping_Ntfn_Slot      : constant Cap_Ref := Slot_Base + 79;  -- 4175
   FS_Ping_Ntfn_Slot          : constant Cap_Ref := Slot_Base + 89;  -- 4185
   MLS_Ping_Ntfn_Badged_Slot   : constant Cap_Ref := Slot_Base + 90;  -- 4186
   Config_Ping_Ntfn_Badged_Slot : constant Cap_Ref := Slot_Base + 91; -- 4187

   -- C9 HPET calibration: one 4K device frame mapped at 0x07F00000.
     Hpet_Frame_Slot : constant Cap_Ref := Slot_Base + 92;  -- 4188
     Lapic_Frame_Slot : constant Cap_Ref := Slot_Base + 2062; -- 6158
    -- W2: temporary IOPort cap for the PCI config ports 0xCF8..0xCFF (issued
    -- by Port_Io_Discover_NIC, revoked right after the scan).
    PCI_IOPort_Slot : constant Cap_Ref := Slot_Base + 2063;  -- 6159
   --  H87 MLS Stage 1: dedicated shared frame for MLS ep/reply (before Load_Elf).
   MLS_Shared_Frame_Slot : constant Cap_Ref := Slot_Base + 84;  -- 4180
   --  H87s1 fix: minted copy of MLS shared frame (frame cap maps once per cap).
   --  +54 sits between MLS_Rings_Head_Mint (+49..+53) and FS_EP (+64);
   --  +91 collides with Load_Elf image frames (base +90, ~9 pages for 33 KB ELF).
   MLS_Shared_Frame_Copy_Slot : constant Cap_Ref := Slot_Base + 54;  -- 4150
   --  H87 MLS Stage 2 (Phase B): separate PML4 + page tables + image frames.
   MLS_PML4_Slot        : constant Cap_Ref := Slot_Base + 85;  -- 4181
   MLS_PDPT_Slot        : constant Cap_Ref := Slot_Base + 86;  -- 4182
   MLS_PD_Slot          : constant Cap_Ref := Slot_Base + 87;  -- 4183
   MLS_PT_Lo_Slot       : constant Cap_Ref := Slot_Base + 88;  -- 4184
   --  H87s1 fix: Load_Segment mints a copy at Frame_Slot+64 per page.
   --  Base +90 (4186) -> minted 4250..4254 collides with Image_Frame_Base
   --  (4224..4354 root image).  +55 (4151) -> minted 4215..4219 < 4224;
   --  leaves 9 slots of headroom before FS_EP (+64).
   MLS_Image_Frame_Base : constant Cap_Ref := Slot_Base + 55;  -- 4151

   --  H87 Config Stage 1/2: separate shared frame + PML4 + image frames.
   --  Root image (NetServer minting) spans 4224..~4390 (167 frames, root_task.elf
   --  ~680KB incl. config blob). Free window ~4391..4479 (before FS_Image_Frame_Base
   --  4480). Image frames +300..+308 (4396..4404); Load_Segment mint (+64) lands at
   --  +364..+372 (4460..4468) — both inside the free window, no collision.
   Config_Shared_Frame_Slot      : constant Cap_Ref := Slot_Base + 310;  -- 4406
   Config_Shared_Frame_Copy_Slot : constant Cap_Ref := Slot_Base + 311;  -- 4407
   Config_PML4_Slot        : constant Cap_Ref := Slot_Base + 312;  -- 4408
   Config_PDPT_Slot        : constant Cap_Ref := Slot_Base + 313;  -- 4409
   Config_PD_Slot          : constant Cap_Ref := Slot_Base + 314;  -- 4410
   Config_PT_Lo_Slot       : constant Cap_Ref := Slot_Base + 315;  -- 4411
   Config_Image_Frame_Base : constant Cap_Ref := Slot_Base + 300;  -- 4396

   --  H87 NetServer Stage 1/2: image frames + shared frame + mint offset.
   --  netserver.elf = 40 pages (4412..4451); mint (offset 3200) lands at
   --  7612..7651 — above the MMIO PCI window (4608..~7455), no collision.
   Net_Image_Frame_Base      : constant Cap_Ref := Slot_Base + 316;  -- 4412
   Net_Shared_Frame_Slot     : constant Cap_Ref := Slot_Base + 356;  -- 4452
   Net_Shared_Frame_Copy_Slot : constant Cap_Ref := Slot_Base + 357; -- 4453
   --  9 x 4K DMA window (e1000e RX/TX rings + buffers) @ VA 0x520000.
   --  #5596..5604 — ABOVE the MMIO window.  MMIO's Slot_Cur runs 4608 + Big_B(64)
   --  + Small_R(504) + Net_Pages(32) = up to #5208, so anything below ~#5217
   --  collides (#4454=Config, #4546=FS, #4616/#5096=MMIO).  #5596 is below
   --  Service_EP_Slot (#6144).
   Net_DMA_Frame_Base         : constant Cap_Ref := Slot_Base + 1500; -- 5596..5604
   Net_Mint_Offset           : constant Cap_Ref := 3200;

   --  H87-L (Phase B): mini-bootstrap slots for the root task's own VSpace.
   --  CNode 14 (16384 slots) freed the window above the Net mint (7651).
   --  root_task.elf = ~1087 pages (7660..8746); mint (offset 1200) -> 8860..9946.
   Bootstrap_PML4_Slot      : constant Cap_Ref := Slot_Base + 3556;  -- 7652
   Bootstrap_PDPT_Slot      : constant Cap_Ref := Slot_Base + 3557;  -- 7653
   Bootstrap_PD_Slot        : constant Cap_Ref := Slot_Base + 3558;  -- 7654
   Bootstrap_PT_Lo_Slot     : constant Cap_Ref := Slot_Base + 3559;  -- 7655
   Bootstrap_TCB_Slot       : constant Cap_Ref := Slot_Base + 3560;  -- 7656
   Bootstrap_SC_Slot        : constant Cap_Ref := Slot_Base + 3561;  -- 7657
   Bootstrap_Reply_Slot     : constant Cap_Ref := Slot_Base + 3562;  -- 7658
   Bootstrap_IPC_Frame_Slot : constant Cap_Ref := Slot_Base + 3563;  -- 7659
   Bootstrap_PT_Hi_Slot     : constant Cap_Ref := Slot_Base + 3564;  -- 7660
   Bootstrap_PT_Hi2_Slot    : constant Cap_Ref := Slot_Base + 3565;  -- 7661
   Bootstrap_BootInfo_Copy_Slot : constant Cap_Ref := Slot_Base + 3566; -- 7662
   Bootstrap_Fault_EP_Slot  : constant Cap_Ref := Slot_Base + 3567;  -- 7663
   Bootstrap_BootInfo_Frame_Slot  : constant Cap_Ref := Slot_Base + 3568; -- 7664
   Bootstrap_BootInfo_Frame2_Slot : constant Cap_Ref := Slot_Base + 3569; -- 7665
    Bootstrap_BootInfo_Copy2_Slot  : constant Cap_Ref := Slot_Base + 3570; -- 7666
    Bootstrap_Image_Frame_Base : constant Cap_Ref := Slot_Base + 3571; -- 7667
    Bootstrap_Unbind_Ntfn_Slot : constant Cap_Ref := Slot_Base + 5400; -- 9496 (free: above ELF frames 7667..7904 + mints 8867..9104, below ECAM 12288)
    Bootstrap_Mint_Offset    : constant Cap_Ref := 1200;

   function Launch_FS_Daemon return Word
     with Global => null;

   -- R15 Step 4: launch the flooder test client (minimal TCB + own CSpace,
   -- sharing the root VSpace).  Returns 0 on success.
   function Launch_Flooder return Word
     with Global => null;

   -- R15 Step 2: wire the HPET timer 0 IRQ (non-legacy GSI 2 -> IOAPIC) to a
   -- badged notification (bit 1, 0x0002) and program a 10 ms periodic tick.
   -- Requires Map_Hpet to have run.  Returns 0 on success.
   function Init_Timer_IRQ return Word
      with Global => null;

   -- R15 Step 2: clear the HPET Timer 0 interrupt status (write-1-to-clear on
   -- the General Interrupt Status register, offset 0x20 bit 0).  Required for
   -- the level-triggered HPET: the line stays asserted until cleared, so this
   -- must run before IRQ_Handler_Ack on every tick.
   procedure Clear_Timer_ISR
      with Global => null;

end Schild_Sel4_Syscall;
