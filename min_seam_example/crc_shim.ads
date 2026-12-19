with Interfaces;

package Crc_Shim with SPARK_Mode => On is

   use Interfaces;

   subtype Word is Interfaces.Unsigned_32;
   subtype Byte is Interfaces.Unsigned_8;

   --  NOTE: this range is checked by SPARK tools in SPARK code, but NOT in
   --  non-SPARK code (mstahl-iis' point) -- callers must not rely on it
   --  crossing the boundary; see Safe_Pio_Write in monitor.adb.
   subtype Pin_Id is Natural range 0 .. 15;
   type Bit is range 0 .. 1;

   --  Trusted seam #1: the body is Off glue we TRUST (a register store in
   --  the real project).  Global => null is the assumption On code relies on.
   procedure Pio_Write (Pin : Pin_Id; V : Bit) with Global => null;

   --  Trusted seam #2: body Off.  The Post is the ONLY thing proven code
   --  knows about the body: gnatprove consumes it as a trusted assumption.
   function Crc_Step (C : Word; B : Byte) return Word
     with Global => null,
          Post => Crc_Step'Result /= 0;  -- assumption: never degenerates

end Crc_Shim;
