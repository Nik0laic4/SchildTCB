--  Schild TCB — per-source token bucket (R15 defense-in-depth).
--
--  The liveness gate for the root task: each known source (badge) has a bucket
--  refilled by the calibrated clock.  Consume never blocks — an empty bucket
--  drops the message (Success = False) — so the root task cannot be starved by
--  an unbounded flood from a single domain.  The passive-server MCS scheme
--  (Layer 1) is the primary fix; this is the provable Layer-2 backstop.

package Schild_Token_Bucket
  with SPARK_Mode => On
is
   type Token_Count is new Natural;

   type Token_Bucket is record
      Tokens   : Token_Count := 0;   --  current tokens
      Capacity : Token_Count := 0;   --  burst size (upper bound)
   end record;

   --  Consume one token.  On an empty bucket the caller is dropped (Success =
   --  False) and the bucket is unchanged — never blocked, never negative.
   procedure Consume (B : in out Token_Bucket; Success : out Boolean)
     with Pre  => B.Tokens <= B.Capacity,
          Post => B.Tokens <= B.Capacity
                  and (if Success then
                         B.Tokens = B.Tokens'Old - 1
                       else
                         B.Tokens = B.Tokens'Old and B.Tokens'Old = 0);

   --  Refill by N tokens, saturating at Capacity (bounded, no overflow).
   procedure Refill (B : in out Token_Bucket; N : Token_Count)
     with Pre  => B.Tokens <= B.Capacity,
          Post => B.Tokens <= B.Capacity
                  and (if N <= B.Capacity - B.Tokens'Old then
                         B.Tokens = B.Tokens'Old + N
                       else
                         B.Tokens = B.Capacity);

end Schild_Token_Bucket;
