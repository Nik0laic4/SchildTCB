-- Copyright (C) 2026 Aleksandr Irganov
-- SPDX-License-Identifier: GPL-2.0-only

-- =============================================================================
-- Schild TCB -- Ada/SPARK root task for seL4 on AArch64.
--
-- This is the "Ada root-задача на AArch64" milestone: the same Zero-Footprint-
-- Profile runtime validated by the bare-metal smoke test (hello_world.adb) is
-- used to run the root task under seL4.  Its only I/O is the seL4 debug console
-- (seL4_SysDebugPutChar via Sel4_Syscall.Debug_Put_Char).  There is no OS to
-- return to, so the task halts in a busy loop after printing.
-- =============================================================================

with Sel4_Syscall; use Sel4_Syscall;
with Interfaces;   use Interfaces;
with Schild_Net_Core_C;
pragma Elaborate_All (Schild_Net_Core_C);
with Schild_Maintenance;
pragma Elaborate_All (Schild_Maintenance);

procedure Schild_Arm_Root_Task
  with SPARK_Mode => On
is
   --  QEMU-only detection: 1 = virtio-mmio present (-M virt), 0 = bcm2711.
   function Schild_Is_Qemu return Unsigned_64
     with Import, Convention => C, External_Name => "schild_is_qemu",
          Global => null;

   --  Map the virtio-net device into the VSpace and read its MAC (mechanism).
   function Get_Virtio_MAC return Unsigned_64
     with Import, Convention => C, External_Name => "schild_virtio_mac",
          Global => null;

   --  Net child as a real process: the root initializes the device, then an
   --  isolated child in its OWN VSpace (separate page table + ASID, loaded
   --  from an embedded child ELF) runs the driver IRQ path + protocol stack.
   function Net_Elf_Child_Test return Unsigned_64
     with Import, Convention => C, External_Name => "schild_net_elf_child_test",
          Global => null;

   --  GENET (Pi 4 Ethernet) ARP + ICMP echo test (192.168.4.2 -> 192.168.4.1).
   --  Returns 0=OK, 1=init failed, 2=no ARP reply, 3=no ICMP reply.
   function Genet_Arp_Icmp_Test return Unsigned_64
     with Import, Convention => C, External_Name => "genet_arp_icmp_test",
          Global => null;

   --  GENET DHCP DISCOVER/OFFER test (broadcast to a DHCP server).
   function Genet_Dhcp_Test return Unsigned_64
     with Import, Convention => C, External_Name => "genet_dhcp_test",
          Global => null;

   --  GENET TCP client + HTTP GET (ARP + SYN/SYN-ACK + GET + response).
   function Genet_Tcp_Test return Unsigned_64
     with Import, Convention => C, External_Name => "genet_tcp_test",
          Global => null;

   --  GENET DNS A query (UDP, ARP + query + parse reply).
   function Genet_Dns_Test return Unsigned_64
     with Import, Convention => C, External_Name => "genet_dns_test",
          Global => null;

   --  GENET TCP server (passive open: SYN -> SYN-ACK -> ACK).
   function Genet_Tcp_Server_Test return Unsigned_64
     with Import, Convention => C, External_Name => "genet_tcp_server_test",
          Global => null;

   --  GENET consolidated stack: one init -> ARP -> DHCP -> TCP/HTTP -> DNS.
   function Genet_Net_Run return Unsigned_64
     with Import, Convention => C, External_Name => "genet_net_run",
          Global => null;

   --  GENET stack in an ELF child (own VSpace): returns the child badge 42.
   function Genet_Elf_Child_Test return Unsigned_64
     with Import, Convention => C, External_Name => "genet_elf_child_test",
          Global => null;

   --  GENET-TIMER-1: ARM generic-timer IRQ (PPI 30) smoke test (root CSpace).
   function Genet_Timer_Test return Unsigned_64
     with Import, Convention => C, External_Name => "genet_timer_test",
          Global => null;

   Counter : Word := 0;
   Mac     : Unsigned_64;
   Hex     : constant String := "0123456789abcdef";

   procedure Put_Byte (B : Unsigned_64) is
   begin
      Debug_Put_Char (Hex (Integer (Shift_Right (B, 4) and 16#F#) + 1));
      Debug_Put_Char (Hex (Integer (B and 16#F#) + 1));
   end Put_Byte;
begin
   Debug_Put_Line ("==== Schild TCB: Ada/SPARK seL4 root task (AArch64) ====");
   Debug_Put_Line ("Root task running under seL4 (DebugPutChar via svc #0).");

   --  A bounded loop so the binary exercises arithmetic and a counter.
   for I in 1 .. 5 loop
      Counter := Counter + Word (I);
   end loop;

   Debug_Put_Str ("sum(1..5) = 0x");
   Debug_Put_Hex (Counter);
   Debug_Put_Line ("");

   Debug_Put_Line ("Hello from Ada (seL4 AArch64 root task)!");

   --  GENET-TIMER-1: ARM generic-timer IRQ (PPI 30) smoke test.
   declare
      T : constant Unsigned_64 := Genet_Timer_Test;
   begin
      if T = 1 then
         Debug_Put_Line ("genet timer: OK");
      else
         Debug_Put_Line ("genet timer: failed");
      end if;
   end;

   --  GENET (Pi 4 Ethernet) stack in an ELF child (own VSpace).
   declare
      R : constant Unsigned_64 := Genet_Elf_Child_Test;
   begin
      if R = 42 then
         Debug_Put_Line ("genet child: OK (own VSpace)");
      else
         Debug_Put_Line ("genet child: failed");
      end if;
   end;

   --  Map the virtio-mmio device region and read the virtio-net MAC.  The
   --  virtio-net device is QEMU-only (-M virt), so skip it on the Pi 4.
   if Schild_Is_Qemu = 1 then
      Mac := Get_Virtio_MAC;
      if Mac /= 0 then
         Debug_Put_Str ("virtio-net MAC = ");
         for I in 0 .. 5 loop
            Put_Byte (Shift_Right (Mac, 8 * I) and 16#FF#);
            if I < 5 then
               Debug_Put_Char (':');
            end if;
         end loop;
         Debug_Put_Line ("");
      else
         Debug_Put_Line ("virtio-net: mapping failed");
      end if;

      --  Net child as a real process: the root initializes the device, hands it
      --  to a child in its own VSpace (loaded from an embedded ELF) which runs
      --  the driver IRQ path + protocol stack and signals badge 42 back.
      declare
         B : constant Unsigned_64 := Net_Elf_Child_Test;
      begin
         if B = 42 then
            Debug_Put_Line ("virtio-net: OK (own VSpace + ELF child)");
         else
            Debug_Put_Line ("virtio-net elf child: failed");
         end if;
      end;
   else
      Debug_Put_Line ("virtio-net: skipped (QEMU-only)");
   end if;

   --  Halt: the kernel does not expect the root task to return.
   loop
      null;
   end loop;
end Schild_Arm_Root_Task;
