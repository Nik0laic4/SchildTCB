package body Schild_Cap_Space with
  SPARK_Mode => On
is

   procedure Cap_Mint
     (Table    : in out Cap_Table;
      Src      : in     Cap_Index;
      Dest     : in     Cap_Index;
      New_Right: in     Cap_Rights;
      Badge    : in     Badge_Value;
      Success  :    out Boolean)
   is
   begin
      if Is_Null (Table (Src)) then
         Success := False;
         return;
      end if;
      Table (Dest) := Table (Src);
      Table (Dest).Rights := Table (Src).Rights and New_Right;
      Table (Dest).Parent := Cap_Id (Src);
      Table (Dest).Badge  := Badge;
      --  The Pre (Src.Depth < Cap_Depth'Last) guarantees no overflow, so the
      --  depth strictly increases along each mint edge (well-founded order).
      Table (Dest).Depth := Table (Src).Depth + 1;
      Success := True;
   end Cap_Mint;

   procedure Cap_Copy
     (Table    : in out Cap_Table;
      Src      : in     Cap_Index;
      Dest     : in     Cap_Index;
      Success  :    out Boolean)
   is
   begin
      if Is_Null (Table (Src)) then
         Success := False;
         return;
      end if;
      Table (Dest) := Table (Src);
      Success := True;
   end Cap_Copy;

   function Reach_Ancestor
     (Table    : Cap_Table;
      Node     : Parent_Id;
      Ancestor : Cap_Index;
      Steps    : Cap_Depth) return Boolean
   is
   begin
      if Steps = 0 then
         return False;
      elsif Node = Cap_Id (Ancestor) then
         return True;
      elsif Node = Null_Cap_Id then
         return False;
      else
         return Reach_Ancestor (Table, Table (Cap_Index (Node)).Parent,
                                Ancestor, Steps - 1);
      end if;
   end Reach_Ancestor;

   --  Monotonicity of Reach_Ancestor in its step bound: reachability in at most
   --  S steps implies reachability in at most S + 1 steps.
   procedure Lemma_Reach_Inc
     (Table    : Cap_Table;
      Node     : Parent_Id;
      Ancestor : Cap_Index;
      S        : Cap_Depth)
   with
     Ghost,
     Subprogram_Variant => (Decreases => S),
     Pre  => S < Cap_Depth'Last and Reach_Ancestor (Table, Node, Ancestor, S),
     Post => Reach_Ancestor (Table, Node, Ancestor, S + 1);

   procedure Lemma_Reach_Inc
     (Table    : Cap_Table;
      Node     : Parent_Id;
      Ancestor : Cap_Index;
      S        : Cap_Depth)
   is
   begin
      if Node = Cap_Id (Ancestor) or else Node = Null_Cap_Id or else S = 0 then
         null;
      else
         Lemma_Reach_Inc (Table, Table (Cap_Index (Node)).Parent, Ancestor, S - 1);
      end if;
   end Lemma_Reach_Inc;

   --  One-step backward closure of the derivation relation: a strict descendant
   --  of Ancestor whose parent is neither Ancestor itself nor the null cap has a
   --  parent that is itself a strict descendant of Ancestor.
   procedure Lemma_Derived_Parent
     (Table    : Cap_Table;
      Child    : Cap_Index;
      Ancestor : Cap_Index;
      Parent   : Cap_Index)
   with
     Ghost,
     Pre  => Is_Derived_From (Table, Child, Ancestor)
               and Table (Child).Parent = Cap_Id (Parent)
               and Parent /= Ancestor
               and Ancestor /= 0,
     Post => Is_Derived_From (Table, Parent, Ancestor);

   procedure Lemma_Derived_Parent
     (Table    : Cap_Table;
      Child    : Cap_Index;
      Ancestor : Cap_Index;
      Parent   : Cap_Index)
   is
   begin
      pragma Assert (Reach_Ancestor (Table, Cap_Id (Parent), Ancestor, Cap_Depth'Last));
      pragma Assert (Cap_Id (Parent) /= Cap_Id (Ancestor));
      pragma Assert (Cap_Id (Parent) /= Null_Cap_Id);
      pragma Assert
        (Reach_Ancestor (Table, Table (Parent).Parent, Ancestor, Cap_Depth'Last - 1));
      Lemma_Reach_Inc (Table, Table (Parent).Parent, Ancestor, Cap_Depth'Last - 1);
   end Lemma_Derived_Parent;

   procedure Cap_Revoke
     (Table    : in out Cap_Table;
      Slot     : in     Cap_Index)
   is
      Old_Table    : constant Cap_Table := Table;
      Is_Descendant : constant array (Cap_Index) of Boolean :=
        [for I in Cap_Index => Is_Derived_From (Old_Table, I, Slot)];
   begin
      --  Establish (over the frozen entry table) that strict derivation is
      --  closed upward: the parent of a strict descendant is Slot itself or
      --  another strict descendant.
      for K in Cap_Index loop
         pragma Loop_Invariant
           (for all J in Cap_Index =>
              (if J < K
                 and Is_Descendant (J)
                 and Old_Table (J).Parent /= Cap_Id (Slot)
                 and Old_Table (J).Parent /= Null_Cap_Id
               then Is_Descendant (Cap_Index (Old_Table (J).Parent))));
         if Is_Descendant (K)
           and Old_Table (K).Parent /= Cap_Id (Slot)
           and Old_Table (K).Parent /= Null_Cap_Id
         then
            Lemma_Derived_Parent
              (Old_Table, K, Slot, Cap_Index (Old_Table (K).Parent));
         end if;
      end loop;

      --  Revoke the target slot, then null every orphan one derivation-depth
      --  level per pass (children before parents: Well_Founded gives
      --  Depth(child) = Depth(parent) + 1).  Nulling clears only the kind, so
      --  Depth/Parent are preserved and Well_Founded is maintained across the
      --  sweep; the explicit depth guard makes the induction over D provable.
      Table (Slot).The_Kind := Cap_Null;

      for D in Cap_Depth'First .. Cap_Depth'Last + 1 loop
         pragma Loop_Invariant (Table (Slot).The_Kind = Cap_Null);
         pragma Loop_Invariant (Well_Founded (Table));
         pragma Loop_Invariant
           (for all I in Cap_Index =>
              (if Is_Descendant (I) and Table (I).Depth < D
               then Is_Null (Table (I))));

         for I in Cap_Index loop
            pragma Loop_Invariant (Table (Slot).The_Kind = Cap_Null);
            pragma Loop_Invariant (Well_Founded (Table));
            pragma Loop_Invariant
              (for all J in Cap_Index =>
                 (if Is_Descendant (J) and Table (J).Depth < D
                  then Is_Null (Table (J))));
            pragma Loop_Invariant
              (for all J in Cap_Index =>
                 (if J < I and Is_Descendant (J) and Table (J).Depth = D
                  then Is_Null (Table (J))));

            if Table (I).The_Kind /= Cap_Null
              and then Table (I).Parent /= Null_Cap_Id
              and then Table (Cap_Index (Table (I).Parent)).The_Kind = Cap_Null
              and then Table (I).Depth = D
            then
               Table (I).The_Kind := Cap_Null;
            end if;
         end loop;
      end loop;
   end Cap_Revoke;

   procedure Cap_Delete
     (Table    : in out Cap_Table;
      Slot     : in     Cap_Index)
   is
   begin
      Table (Slot).The_Kind := Cap_Null;
   end Cap_Delete;

   procedure Cap_Retype
     (Table      : in out Cap_Table;
      Untyped    : in     Cap_Index;
      New_Type   : in     Cap_Type;
      Size_Bits  : in     Unsigned_32;
      New_Slot   : in     Cap_Index;
      Success    :    out Boolean)
   is
   begin
      if Table (Untyped).The_Kind /= Cap_Untyped then
         Success := False;
         return;
      end if;
      if not (New_Type in Physical_Cap) then
         Success := False;
         return;
      end if;
      Table (New_Slot) := Null_Node;
      Table (New_Slot).The_Kind  := New_Type;
      Table (New_Slot).Rights    := Right_All;
      Table (New_Slot).Phys_Addr := Table (Untyped).Phys_Addr;
      Table (New_Slot).Size_Bits := Size_Bits;
      Table (New_Slot).Parent    := Null_Cap_Id;
      Table (New_Slot).Depth     := 0;
      Table (Untyped).The_Kind := Cap_Null;
      Success := True;
   end Cap_Retype;

   function Is_Derived_From
     (Table : Cap_Table; Child, Ancestor : Cap_Index) return Boolean
   is
   begin
      return Reach_Ancestor (Table, Table (Child).Parent, Ancestor, Cap_Depth'Last);
   end Is_Derived_From;

end Schild_Cap_Space;
