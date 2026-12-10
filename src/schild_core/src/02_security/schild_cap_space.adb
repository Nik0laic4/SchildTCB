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

   procedure Cap_Revoke
     (Table    : in out Cap_Table;
      Slot     : in     Cap_Index)
   is
   begin
      --  Revoke the target slot, then null every orphan one derivation-depth
      --  level per pass (children before parents: Well_Founded gives
      --  Depth(child) = Depth(parent) + 1).  Nulling clears only the kind, so
      --  Depth/Parent are preserved and Well_Founded is maintained across the
      --  sweep; the explicit depth guard makes the induction over D provable.
      Table (Slot).The_Kind := Cap_Null;

      for D in Cap_Depth loop
         pragma Loop_Invariant (Table (Slot).The_Kind = Cap_Null);
         pragma Loop_Invariant (Well_Founded (Table));
         for I in Cap_Index loop
            pragma Loop_Invariant (Table (Slot).The_Kind = Cap_Null);
            pragma Loop_Invariant (Well_Founded (Table));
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
      Target  : constant Cap_Id := Cap_Id (Ancestor);
      Current : Parent_Id := Table (Child).Parent;
   begin
      -- Direct parent (basis for the spec post): checked before the loop so
      -- the postcondition discharges without loop reasoning.
      if Current = Target then
         return True;
      end if;
      -- Walk ancestors up to Cap_Depth'Last steps; stop at the null cap.
      for I in Cap_Depth loop
         if Current = Null_Cap_Id then
            return False;
         end if;
         Current := Table (Cap_Index (Current)).Parent;
         if Current = Target then
            return True;
         end if;
      end loop;
      return False;
   end Is_Derived_From;

end Schild_Cap_Space;
