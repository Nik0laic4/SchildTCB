with Schild_Mlkem_Kem;    use Schild_Mlkem_Kem;
with Schild_Mlkem_Indcpa; use Schild_Mlkem_Indcpa;
with Schild_Mlkem_Sym;    use Schild_Mlkem_Sym;
with Schild_Shake;        use Schild_Shake;
with Interfaces;          use Interfaces;
with Ada.Text_IO;         use Ada.Text_IO;

procedure Kat_Run is
   Hex : constant String := "0123456789ABCDEF";

   function HexVal (C : Character) return Unsigned_8 is
   begin
      if C in '0' .. '9' then
         return Unsigned_8 (Character'Pos (C) - Character'Pos ('0'));
      elsif C in 'A' .. 'F' then
         return Unsigned_8 (Character'Pos (C) - Character'Pos ('A') + 10);
      else
         return Unsigned_8 (Character'Pos (C) - Character'Pos ('a') + 10);
      end if;
   end HexVal;

   procedure Put_Hex (B : Unsigned_8) is
   begin
      Put (Hex (Integer (B / 16) + 1));
      Put (Hex (Integer (B mod 16) + 1));
   end Put_Hex;

   Line : String (1 .. 192);
   Last : Natural;
   Input : Byte_Array (0 .. 95);
   Pk : Buf_1184;
   Sk : Buf_2400;
   Ct : Buf_1088;
   Ss : Seed_32;
   M : Seed_32;
begin
   Get_Line (Line, Last);
   for I in 0 .. 95 loop
      Input (I) := Shift_Left (HexVal (Line (2 * I + 1)), 4)
                   or HexVal (Line (2 * I + 2));
   end loop;

   Kem_Keypair (Pk, Sk, Input (0 .. 63));

   for I in 0 .. 31 loop
      M (I) := Input (64 + I);
   end loop;
   Kem_Encaps (Ct, Ss, Pk, M);

   for I in 0 .. 1183 loop
      Put_Hex (Pk (I));
   end loop;
   for I in 0 .. 2399 loop
      Put_Hex (Sk (I));
   end loop;
   for I in 0 .. 1087 loop
      Put_Hex (Ct (I));
   end loop;
   for I in 0 .. 31 loop
      Put_Hex (Ss (I));
   end loop;
   New_Line;
end Kat_Run;
