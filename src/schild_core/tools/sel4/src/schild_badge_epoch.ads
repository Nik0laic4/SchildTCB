--  Schild TCB — monotonic badge epoch (single process identity).
--
--  Replaces the PID = Slot + Generation*Max_Processes scheme (whose per-slot
--  generation saturates silently) with a single monotonic 64-bit counter.  The
--  badge is the identity both on the kernel side (the seL4 badge minted onto
--  the endpoint cap) and on the root-task side (the process table key), so the
--  two identity spaces can no longer diverge.
--
--  Badge width is 64 bits on x86_64 MCS; the value is fixed to the seL4
--  bitfield width at startup (see the boot smoke test) and is a compile-time
--  constant here.

with Interfaces; use Interfaces;

package Schild_Badge_Epoch
  with SPARK_Mode => On
is
   type Epoch_Badge is mod 2**64;
   Null_Badge : constant Epoch_Badge := 0;

   --  The epoch counter (visible so the Global contract can name it).  Only
   --  Allocate_Badge advances it; readers use Is_Allocated.
   Next_Epoch : Epoch_Badge := 0;

   --  Allocate a fresh, non-zero badge and advance the epoch.  Monotonic: no
   --  per-slot structure, so the practical saturation of a per-slot counter is
   --  gone; the only exhaustion is the (astronomical) full 64-bit wrap.
   procedure Allocate_Badge (B : out Epoch_Badge)
     with Global => (In_Out => Next_Epoch),
          Pre    => Next_Epoch < Epoch_Badge'Last,
          Post   => B = Next_Epoch'Old + 1 and B /= 0;

   --  True iff B was ever handed out by Allocate_Badge (and is non-null).
   function Is_Allocated (B : Epoch_Badge) return Boolean
     with Global => (Input => Next_Epoch),
          Post   => Is_Allocated'Result = (B /= 0 and B <= Next_Epoch);

end Schild_Badge_Epoch;
