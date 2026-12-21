with Interfaces;
package Schild_E1000e with SPARK_Mode => Off is
   type Unsigned_8_Array is array (Integer range <>) of Interfaces.Unsigned_8;
   type Mac_Addr is array (0 .. 5) of Interfaces.Unsigned_8;
   procedure Init;
   -- Initialize using a pre-mapped MMIO window (Ring 3 / NetServer path).
   -- MMIO_VAddr is the virtual address the Root Task mapped the device BAR0 to
   -- (e.g. 0x600000 via X86PageMap). No PCI scan, no page-table edit, no IOAPIC.
   procedure Init_MMIO (MMIO_VAddr : Interfaces.Unsigned_64);
   function Is_Ready return Boolean;
   -- Return the device MAC read from RAR0 during Init_MMIO (real NIC address).
   function Get_MAC return Mac_Addr;
   procedure Send_Packet (Data : Unsigned_8_Array; Len : Interfaces.Unsigned_16);
   -- Poll for received packet. Returns True if packet was received.
   function Poll_Rx (Buf : out Unsigned_8_Array; Len : out Interfaces.Unsigned_16) return Boolean;
   -- Read a device register (MMIO). In QEMU this yields the vCPU to the event
   -- loop so queued network frames can be delivered to the model.
   procedure Poll_Status;
   -- Acknowledge/clear the device-level interrupt: read ICR (Interrupt Cause
   -- Read) at offset 0xC0, which is read-to-clear and de-asserts INTx. Must be
   -- called before the seL4 IRQ handler is acked, otherwise the device keeps
   -- asserting INTx and the IRQ re-fires immediately.
   procedure Clear_IRQ;
   -- Read the Interrupt Cause Register (0xC0, read-to-clear).  Diagnostic.
   function Read_ICR return Interfaces.Unsigned_32;
   -- Read the Good Packets Received Count (0x4074): increments even when DMA
   -- is blocked, proving the packet physically reached the MAC.  Diagnostic.
   function Read_GPRC return Interfaces.Unsigned_32;
   -- Read RDBAL (0x2800): the low 32 bits of the RX ring's physical base.
   function Read_RDBAL return Interfaces.Unsigned_32;
   -- Actual virtual address of Rx_Ring(0) (should be 0x520080 after the
   -- for'Address use clause).  Diagnostic to verify the address clause took
   -- effect in the NetServer VSpace.
   function Read_Ring_VA return Interfaces.Unsigned_32;
   -- Rx_Ring(0).Addr (the buffer physical address the CPU wrote during init).
   -- If this reads back 0, the CPU's own 0x520000 mapping is broken; if it reads
   -- back the buffer PA but Status stays 0, the divergence is RDBAH/cache/DMA.
   function Read_Rx_Addr return Interfaces.Unsigned_32;
   -- Snapshot of Rx_Ring(0).Addr taken right after the init write (see body).
   function Read_Rx_Addr_At_Init return Interfaces.Unsigned_32;
   -- Missed Packets Count (0x4010) + Receive No Buffers Count (0x40A0):
   -- distinguish "no RX buffers" (RNBC grows) from "DMA went elsewhere" (MPC grows).
   function Read_MPC return Interfaces.Unsigned_32;
   function Read_RNBC return Interfaces.Unsigned_32;
   -- Read the RX Descriptor Head register (0x2810): how many descriptors the
   -- device has DMA-written.  Diagnostic (0 => no frames arrived).
   function Read_RDH return Interfaces.Unsigned_32;
   -- Software RX cursor (Rx_Idx) + RDT + the status of the descriptor the
   -- software cursor points at.  Diagnostic: show whether the poll is looking
   -- at the right descriptor and whether its DD bit is set.
   function Read_Rx_Idx return Interfaces.Unsigned_32;
   function Read_RDT return Interfaces.Unsigned_32;
   function Read_Rx_Status return Interfaces.Unsigned_32;
   -- DD bit of RX descriptor 0 (1 => the device received a frame).  Diagnostic.
   function Rx_DD return Interfaces.Unsigned_32;
   -- STATUS register (0x0008).  Diagnostic: bit 1 = link up (LU).
   function Read_Status return Interfaces.Unsigned_32;
   -- RCTL register (0x0100).  Diagnostic: bit 0 = RX enable (EN).
   function Read_RCTL return Interfaces.Unsigned_32;
   -- CTRL register (0x0000).  Diagnostic: SLU=0x40, FRCSPD=0x800, FRCDPX=0x1000,
   -- RST=0x04000000, PHY_RST=0x80000000.
   function Read_CTRL return Interfaces.Unsigned_32;
end Schild_E1000e;
