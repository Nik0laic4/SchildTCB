--  Schild TCB — passive-server dispatch decision (body).

with Interfaces;

package body Schild_Passive_Dispatcher
  with SPARK_Mode => On
is
   use Interfaces;

   function Is_Client_Call (Badge : Epoch_Badge) return Boolean is
   begin
      return (Badge and Client_Badge_Bit) /= 0;
   end Is_Client_Call;

   function Badge_Index (Badge : Epoch_Badge) return Domain_Index is
      Raw : Unsigned_64 := Unsigned_64 (Badge);
      R   : Unsigned_64 := Raw mod Unsigned_64 (Max_Domains);
   begin
      return Domain_Index (R + 1);
   end Badge_Index;

   procedure Dispatch
     (Buckets : in out Bucket_Table;
      Idx     :        Domain_Index;
      Allowed :        Boolean;
      Action  :    out Dispatch_Action)
   is
      Ok : Boolean;
   begin
      --  I-2: the token bucket is the FIRST step, before the MLS check.
      Consume (Buckets (Idx), Ok);
      if Ok and then Allowed then
         Action := Process;
      else
         Action := Drop;
      end if;
   end Dispatch;

end Schild_Passive_Dispatcher;
