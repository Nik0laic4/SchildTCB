--  Schild TCB — kernel effect model (R-5 backstop).
--
--  The syscall shim (Schild_Sel4_Syscall) is Global => null, so the kernel's
--  capability-space effects (retype/mint/delete) are invisible to the Tier-A
--  proof — a caller can be proved "stable" while the kernel world changed.
--  This package is the provable model of those effects: a bounded capability
--  space (Free/Occupied slots) with Retype/Mint/Delete transitions.  On-wrappers
--  over the shim update this model, so the proof sees the cap-space effect while
--  the shim body stays trusted only for "the kernel actually did it".

package Schild_Kernel_Effect_Model
  with SPARK_Mode => On
is
   Max_Slots : constant := 64;

   subtype Slot_Index is Integer range 1 .. Max_Slots;

   type Slot_State is (Free, Occupied);

   --  The capability space: a bounded set of slots, each Free or Occupied.
   type Cap_Space is array (Slot_Index) of Slot_State;

   --  All slots free (the empty capability space).
   Empty : constant Cap_Space := (others => Free);

   --  Retype: occupy a free slot (a new kernel object is created there).
   procedure Retype (CS : in out Cap_Space; Slot : Slot_Index)
     with Pre  => CS (Slot) = Free,
          Post => CS (Slot) = Occupied
                  and (for all I in Slot_Index =>
                         (if I /= Slot then CS (I) = CS'Old (I)));

   --  Delete: free an occupied slot (the capability is destroyed).
   procedure Delete (CS : in out Cap_Space; Slot : Slot_Index)
     with Pre  => CS (Slot) = Occupied,
          Post => CS (Slot) = Free
                  and (for all I in Slot_Index =>
                         (if I /= Slot then CS (I) = CS'Old (I)));

   --  Mint: derive a capability into a free slot from an occupied source.
   procedure Mint (CS : in out Cap_Space; Src, Dest : Slot_Index)
     with Pre  => CS (Src) = Occupied and CS (Dest) = Free and Src /= Dest,
          Post => CS (Dest) = Occupied and CS (Src) = Occupied
                  and (for all I in Slot_Index =>
                         (if I /= Dest then CS (I) = CS'Old (I)));

   --  Is a slot occupied?  (query over the model)
   function Is_Occupied (CS : Cap_Space; Slot : Slot_Index) return Boolean is
     (CS (Slot) = Occupied);

end Schild_Kernel_Effect_Model;
