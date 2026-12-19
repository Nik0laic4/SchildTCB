with Interfaces;

package body Crc_Shim with SPARK_Mode => Off is

   procedure Pio_Write (Pin : Pin_Id; V : Bit) is
   begin
      null;  -- real body would store to the PIO register at Pin
   end Pio_Write;

   function Crc_Step (C : Word; B : Byte) return Word is
      R : Word := Interfaces.Rotate_Left (C, 1);
   begin
      R := R xor (Word (B) or 1);
      --  trusted: body is Off, gnatprove assumes the Post; this line is what
      --  the assumption relies on (a XOR can cancel to zero).
      if R = 0 then
         R := 1;
      end if;
      return R;
   end Crc_Step;

end Crc_Shim;
