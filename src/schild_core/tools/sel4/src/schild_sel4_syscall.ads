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
with Schild_Slot_Map; use Schild_Slot_Map;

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
   --  The root CNode is 2^19 slots (524288); the boot-time untyped-cap region
   --  ends well below Slot_Base.  Every dynamically-created object is placed
   --  at a slot >= Slot_Base so it can never collide with the untyped region.
   --
   --  The slot constants are DATA, not hand-maintained lists: they are
   --  generated from tools/sel4/src/slot_map.toml (single source of truth)
   --  by scripts/gen_slot_map.py into Schild_Slot_Map, re-exported here via
   --  `use Schild_Slot_Map`.  Slot_Base and every Xxx_Slot live in that package.
   -- ========================================================================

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

   -- H87 NetServer: per-page mint offset (slot placements live in Schild_Slot_Map).
   Net_Mint_Offset           : constant Cap_Ref := 3200;

   -- H87-L (Phase B): bootstrap mint offset (slot placements live in Schild_Slot_Map).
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
