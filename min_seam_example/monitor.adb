with Crc_Shim; use Crc_Shim;
with Interfaces; use Interfaces;

procedure Monitor (Config_Pin : Natural; Seed : Word; Digest : out Word)
  with SPARK_Mode => On is

   procedure Safe_Pio_Write (Raw_Pin : Natural; V : Bit) with
     Global => null
   is
   begin
      if Raw_Pin in Pin_Id then
         Pio_Write (Raw_Pin, V);
      else
         Pio_Write (0, V);
      end if;
   end Safe_Pio_Write;

   C : Word := Seed;

begin
   Safe_Pio_Write (Config_Pin, 1);

   for I in Byte loop
      C := Crc_Step (C, I);
      pragma Loop_Invariant (C /= 0);
   end loop;

   pragma Assert (C /= 0);

   Digest := C;
end Monitor;
