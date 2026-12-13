--  Schild TCB — On-wrappers over the syscall shim (body).

pragma Spark_Mode (On);

package body Schild_Kernel_Wrappers is

   procedure Retype_And_Occupy
     (CS            : in out Cap_Space;
      Slot          :        Slot_Index;
      Untyped_Cap   :        Cap_Id;
      Target_Type   :        Unsigned_64;
      Size_Bits     :        Unsigned_32;
      Out_Frame_Cap :    out Cap_Id)
   is
   begin
      Schild_Kernel_Effect_Model.Retype (CS, Slot);   --  model update (proved)
      Schild_Sel4_Ipc.Retype_Untyped                   --  kernel op (trusted)
        (Untyped_Cap, Target_Type, Size_Bits, Out_Frame_Cap);
   end Retype_And_Occupy;

   procedure Delete_And_Free
     (CS         : in out Cap_Space;
      Slot       :        Slot_Index;
      CNode      :        Cap_Id;
      CNode_Slot :        Unsigned_64)
   is
   begin
      Schild_Kernel_Effect_Model.Delete (CS, Slot);   --  model update (proved)
      Schild_Sel4_Ipc.CNode_Delete (CNode, CNode_Slot);   --  kernel op (trusted)
   end Delete_And_Free;

   procedure Mint_And_Occupy
     (CS       : in out Cap_Space;
      Src, Dest :       Slot_Index;
      CNode    :        Cap_Id;
      Src_Cap  :        Cap_Id;
      Dest_Cap :    out Cap_Id;
      Rights   :        Cap_Rights;
      Badge    :        Unsigned_64)
   is
   begin
      Schild_Kernel_Effect_Model.Mint (CS, Src, Dest);   --  model update (proved)
      Schild_Sel4_Ipc.CNode_Mint                          --  kernel op (trusted)
        (CNode, Src_Cap, Dest_Cap, Rights, Badge);
   end Mint_And_Occupy;

end Schild_Kernel_Wrappers;
