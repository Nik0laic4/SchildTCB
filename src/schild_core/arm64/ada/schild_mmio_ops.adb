-- Copyright (C) 2026 Aleksandr Irganov
-- SPDX-License-Identifier: GPL-2.0-only

with Interfaces; use Interfaces;

package body Schild_MMIO_Ops with SPARK_Mode => On is

   --  UntypedRetype message-info word: label=1, extraCaps=1, length=6.
   Retype_Info : constant Word :=
     Shift_Left (1, 12) or Shift_Left (1, 7) or 6;

   --  ARMPageMap message-info word: label = 40 + (SMP shift), extraCaps=1,
   --  length=3.  The shift is the C global g_label_shift read via the seam.
   function Map_Info return Word is
     (Shift_Left (40 + Seam_Label_Shift, 12) or Shift_Left (1, 7) or 3);

   --  Extract the invocation label (error code) from a reply info word:
   --  (info >> 12) & 0xfffff, mirroring sel4_mmio.c info_label().
   function Info_Label (Info : Word) return Word is
     (Shift_Right (Info, 12) and 16#F_FFFF#);

   --  UntypedRetype: retype one object (type / size_bits) from Untyped into
   --  Target_Slot of Cnode.  MR0=type, MR1=size_bits, EC0=cnode, MR4=slot,
   --  MR5=num_objects=1.  Returns the reply label (0 = success).
   function Retype_Object
     (Untyped, Cnode, Target_Slot, Obj_Type, Size_Bits : Word) return Word
   is
     (Info_Label
        (Seam_Invoke (Untyped, Retype_Info, Obj_Type, Size_Bits, 0, 0,
                      Cnode, Target_Slot, 1)));

   --  ARMPageMap: map Page_Cap into the root VSpace (EC0=3) at Vaddr with the
   --  given cache attribute.  MR0=vaddr, MR1=rights=3, MR2=attr.  Returns the
   --  reply label (0 = success).
   function Map_Page (Page_Cap, Vaddr, Attr : Word) return Word is
     (Info_Label (Seam_Invoke (Page_Cap, Map_Info, Vaddr, 3, Attr, 0, 3, 0, 0)));

   ----------------------------------------------------------------------------

   procedure Page_Clean (Start, End_Addr : Word; Result : out Word) is
   begin
      Seam_Cache_Maint (Start, End_Addr);
      Result := 0;
   end Page_Clean;

   procedure Page_Invalidate (Start, End_Addr : Word; Result : out Word) is
   begin
      Seam_Cache_Maint (Start, End_Addr);
      Result := 0;
   end Page_Invalidate;

   procedure Map_Mmio_4k (Phys, Vaddr : Word; Result : out Word) is
      Untyped, Slot : Word;
      Ok : Boolean;
      R  : Word;
   begin
      Seam_Map4k_Prepare (Phys, Untyped, Slot, Ok);
      if not Ok then
         Result := 0;
         return;
      end if;

      for I in 0 .. Small_Page_Count - 1 loop
         R := Retype_Object (Untyped, 2, Slot + Word (I), 7, 12);
         if R /= 0 then
            Seam_Map4k_Abort;
            Result := 0;
            return;
         end if;

         R := Map_Page (Slot + Word (I),
                        Vaddr + Word (I) * Small_Page_Size, 0);
         if R /= 0 then
            Seam_Map4k_Abort;
            Result := 0;
            return;
         end if;
      end loop;

      Seam_Map4k_Commit (Untyped, Phys, Slot);
      Result := Vaddr;
   end Map_Mmio_4k;

   procedure Alloc_Dma_2m (Vaddr, Cached : Word; Result : out Word) is
      Untyped, Slot : Word;
      Ok : Boolean;
      R  : Word;
   begin
      Seam_Dma_Setup (Untyped, Slot, Ok);
      if not Ok then
         Result := 0;
         return;
      end if;

      R := Retype_Object (Untyped, 2, Slot, 8, 21);
      if R = 0 then
         if Cached = 0 then
            R := Map_Page (Slot, Vaddr, 0);
         else
            R := Map_Page (Slot, Vaddr, 3);
         end if;
      end if;

      if R = 0 then
         Seam_Dma_Commit (Slot);
         Result := Seam_Dma_Paddr;
      else
         Result := 0;
      end if;
   end Alloc_Dma_2m;

end Schild_MMIO_Ops;
