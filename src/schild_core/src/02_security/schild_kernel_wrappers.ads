--  Schild TCB — On-wrappers over the syscall shim (R-5 / kernel effect model).
--
--  The syscall shim is Global => null, so the kernel's capability-space
--  effects (retype/mint/delete) are invisible to the proof.  These wrappers
--  pair each cap-management operation with the corresponding update of
--  Schild_Kernel_Effect_Model.Cap_Space: the model update is proved, and only
--  "the kernel actually executed the syscall" stays trusted (the shim body,
--  which is off-ledgered).  The Tier-A proof then sees the cap-space effect.

with Interfaces;                use Interfaces;
with Schild_Kernel_Effect_Model; use Schild_Kernel_Effect_Model;
with Schild_Sel4_Ipc;

package Schild_Kernel_Wrappers
  with SPARK_Mode => On
is
   use Schild_Sel4_Ipc;

   --  Retype an untyped region and occupy Slot in the model.
   procedure Retype_And_Occupy
     (CS            : in out Cap_Space;
      Slot          :        Slot_Index;
      Untyped_Cap   :        Cap_Id;
      Target_Type   :        Unsigned_64;
      Size_Bits     :        Unsigned_32;
      Out_Frame_Cap :    out Cap_Id)
     with Pre  => CS (Slot) = Free and Untyped_Cap /= Null_Cap,
          Post => CS (Slot) = Occupied
                  and (for all I in Slot_Index =>
                         (if I /= Slot then CS (I) = CS'Old (I)));

   --  Delete a capability and free Slot in the model.
   procedure Delete_And_Free
     (CS         : in out Cap_Space;
      Slot       :        Slot_Index;
      CNode      :        Cap_Id;
      CNode_Slot :        Unsigned_64)
     with Pre  => CS (Slot) = Occupied and CNode /= Null_Cap,
          Post => CS (Slot) = Free
                  and (for all I in Slot_Index =>
                         (if I /= Slot then CS (I) = CS'Old (I)));

   --  Mint a capability from Src into Dest and occupy Dest in the model.
   procedure Mint_And_Occupy
     (CS       : in out Cap_Space;
      Src, Dest :       Slot_Index;
      CNode    :        Cap_Id;
      Src_Cap  :        Cap_Id;
      Dest_Cap :    out Cap_Id;
      Rights   :        Cap_Rights;
      Badge    :        Unsigned_64)
     with Pre  => CS (Src) = Occupied and CS (Dest) = Free and Src /= Dest
                  and CNode /= Null_Cap and Src_Cap /= Null_Cap,
          Post => CS (Dest) = Occupied and CS (Src) = Occupied
                  and (for all I in Slot_Index =>
                         (if I /= Dest then CS (I) = CS'Old (I)));

end Schild_Kernel_Wrappers;
