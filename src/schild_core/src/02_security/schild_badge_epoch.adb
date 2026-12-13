--  Schild TCB — monotonic badge epoch (body).

pragma Spark_Mode (On);

package body Schild_Badge_Epoch is

   procedure Allocate_Badge (B : out Epoch_Badge) is
   begin
      B := Next_Epoch + 1;
      Next_Epoch := B;
   end Allocate_Badge;

   function Is_Allocated (B : Epoch_Badge) return Boolean is
   begin
      return B /= 0 and then B <= Next_Epoch;
   end Is_Allocated;

end Schild_Badge_Epoch;
