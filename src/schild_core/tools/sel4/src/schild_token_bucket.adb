--  Schild TCB — per-source token bucket (body).

pragma Spark_Mode (On);

package body Schild_Token_Bucket is

   procedure Consume (B : in out Token_Bucket; Success : out Boolean) is
   begin
      if B.Tokens > 0 then
         B.Tokens := B.Tokens - 1;
         Success  := True;
      else
         Success := False;   --  empty: drop, do not block
      end if;
   end Consume;

   procedure Refill (B : in out Token_Bucket; N : Token_Count) is
   begin
      if N <= B.Capacity - B.Tokens then
         B.Tokens := B.Tokens + N;
      else
         B.Tokens := B.Capacity;
      end if;
   end Refill;

end Schild_Token_Bucket;
