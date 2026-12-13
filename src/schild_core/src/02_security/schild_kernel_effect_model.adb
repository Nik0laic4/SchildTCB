--  Schild TCB — kernel effect model (body).

pragma Spark_Mode (On);

package body Schild_Kernel_Effect_Model is

   procedure Retype (CS : in out Cap_Space; Slot : Slot_Index) is
   begin
      CS (Slot) := Occupied;
   end Retype;

   procedure Delete (CS : in out Cap_Space; Slot : Slot_Index) is
   begin
      CS (Slot) := Free;
   end Delete;

   procedure Mint (CS : in out Cap_Space; Src, Dest : Slot_Index) is
      pragma Unreferenced (Src);   --  the source stays occupied (unchanged)
   begin
      CS (Dest) := Occupied;
   end Mint;

end Schild_Kernel_Effect_Model;
