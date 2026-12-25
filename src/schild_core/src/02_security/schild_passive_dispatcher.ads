--  Schild TCB — passive-server dispatch decision (R15, Layer 2 backstop).
--
--  The proved core of the passive server: the pure, state-machine decision
--  that runs inside the thin seL4 ReplyRecv loop of the runtime overlay.
--
--  Invariant I-2 (order of validation): the per-domain token bucket is
--  consumed FIRST, before any MLS/compartment check and before any Cap_Space
--  mutation.  An exhausted bucket or a denied request yields Drop with the
--  bucket left unchanged (never blocked, never negative); only an allowed
--  request with a token yields Process and decrements the bucket.

with Schild_Badge_Epoch;
with Schild_Token_Bucket;

package Schild_Passive_Dispatcher
  with SPARK_Mode => On
is
   use Schild_Token_Bucket;
   use Schild_Badge_Epoch;

   Max_Domains : constant := 64;

   type Domain_Index is range 1 .. Max_Domains;

   type Bucket_Table is array (Domain_Index) of Token_Bucket;

   type Dispatch_Action is (Drop, Process);

   --  Bit 62 is reserved for synchronous client calls on the Service_EP.  A bound
   --  notification delivers the plain OR of the signal badges (0x1/0x2) with no
   --  high bit set, so the runtime loop branches on bit 62: clear = notification,
   --  set = client.  The per-domain endpoint caps are minted with (Epoch_Badge or
   --  Client_Badge_Bit).
   Client_Badge_Bit : constant Epoch_Badge := 16#4000_0000_0000_0000#;

   function Is_Client_Call (Badge : Epoch_Badge) return Boolean
     with Post => Is_Client_Call'Result = ((Badge and Client_Badge_Bit) /= 0);

   --  Map a non-null client badge (bit 63 set) to a bounded domain index.
   function Badge_Index (Badge : Epoch_Badge) return Domain_Index
     with Pre  => Badge /= Null_Badge and then Is_Client_Call (Badge),
          Post => Badge_Index'Result in Domain_Index;

   --  The dispatch decision.  Idx is the caller's domain (Badge_Index of the
   --  received badge); Allowed is the pre-computed MLS/compartment verdict,
   --  deliberately applied AFTER the token bucket (I-2).  Only a Process
   --  decrements the bucket; Drop leaves it unchanged (the exact decrement and
   --  frame condition are established by Schild_Token_Bucket.Consume's Post).
   procedure Dispatch
     (Buckets : in out Bucket_Table;
      Idx     :        Domain_Index;
      Allowed :        Boolean;
      Action  :    out Dispatch_Action)
     with Pre  => Buckets (Idx).Tokens <= Buckets (Idx).Capacity,
          Post => Buckets (Idx).Tokens <= Buckets (Idx).Capacity
                  and (for all J in Domain_Index =>
                         (if J /= Idx then Buckets (J) = Buckets'Old (J)))
                  and (if Action = Drop then
                         (not Allowed) or Buckets (Idx).Tokens = 0
                       else
                         Allowed);

end Schild_Passive_Dispatcher;
