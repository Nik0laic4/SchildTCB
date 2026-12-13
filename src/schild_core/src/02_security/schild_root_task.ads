--  Schild TCB - root task (PID 1) context.
--  Holds the boot capabilities delegated by the seL4 kernel and the entry point
--  that validates them and starts the task.  The capability space is modelled
--  (Schild_Kernel_Effect_Model) and every retype/mint goes through the
--  On-wrappers (Schild_Kernel_Wrappers), so the Tier-A proof sees the kernel's
--  cap-space effect (R-5).

with System;
with Interfaces;
with Schild_Sel4_Ipc;
with Schild_Kernel_Effect_Model;
with Schild_Kernel_Wrappers;

package Schild_Root_Task with
  SPARK_Mode => On
is
   pragma Elaborate_Body;

   use Schild_Sel4_Ipc;
   use Interfaces;
   use Schild_Kernel_Effect_Model;

   --  Boot capabilities handed to the root task by seL4.
   type Root_Task_Context is record
      Task_Cap       : Cap_Id := Null_Cap;
      CNode_Cap      : Cap_Id := Null_Cap;
      VSpace         : Cap_Id := Null_Cap;
      Ipc_Buffer     : Cap_Id := Null_Cap;
      Untyped_Memory : Cap_Id := Null_Cap;
      Boot_Info_Addr : System.Address := System.Null_Address;
      Cap_Space      : Schild_Kernel_Effect_Model.Cap_Space := Empty;
      Next_Slot      : Slot_Index := 1;
   end record;

   --  Validate capabilities and start the root task.
   procedure Run_Root_Task (Context : in out Root_Task_Context)
     with Pre => Context.Task_Cap /= Null_Cap
                 and Context.CNode_Cap /= Null_Cap
                 and Context.Untyped_Memory /= Null_Cap
                 and Context.Next_Slot = Slot_Index'First
                 and Context.Cap_Space = Empty;

   --  True when the capability is not the null capability.
   function  Is_Valid_Cap (Cap : Cap_Id) return Boolean;

   --  Retype a frame at the next free slot and advance the slot cursor.
   procedure Allocate_Frame
     (Context : in out Root_Task_Context;
      Size    :        Unsigned_64)
     with Pre  => Size <= Unsigned_64 (Unsigned_32'Last)
                  and then Context.Untyped_Memory /= Null_Cap
                  and then Context.Next_Slot < Slot_Index'Last - 1
                  and then Context.Cap_Space (Context.Next_Slot) = Free
                  and then Context.Cap_Space (Context.Next_Slot + 1) = Free,
          Post => Context.Next_Slot = Context.Next_Slot'Old + 1
                  and Context.Cap_Space (Context.Next_Slot'Old) = Occupied
                  and Context.Cap_Space (Context.Next_Slot) = Free
                  and Context.CNode_Cap = Context.CNode_Cap'Old
                  and Context.Untyped_Memory = Context.Untyped_Memory'Old;

   --  Mint a copy of Cap into the next free slot.
   procedure Delegate_Cap (Context : in out Root_Task_Context; Cap : Cap_Id)
     with Pre  => Context.CNode_Cap /= Null_Cap and then Cap /= Null_Cap
                  and then Context.Next_Slot > Slot_Index'First
                  and then Context.Next_Slot < Slot_Index'Last
                  and then Context.Cap_Space (Context.Next_Slot - 1) = Occupied
                  and then Context.Cap_Space (Context.Next_Slot) = Free,
          Post => Context.Next_Slot = Context.Next_Slot'Old + 1
                  and Context.Cap_Space (Context.Next_Slot'Old) = Occupied
                  and Context.CNode_Cap = Context.CNode_Cap'Old;

end Schild_Root_Task;
