-- Copyright (C) 2026 Aleksandr Irganov
-- SPDX-License-Identifier: GPL-2.0-only

pragma Spark_Mode (Off);  --  trusted seam: XOF + rejection retry

package body Schild_Mldsa_Sample is

   Q : constant := 8_380_417;

   procedure Poly_Uniform (A : out Poly; Seed : Seed_32; Nonce : Unsigned_16) is
      Ext : Schild_Shake.Byte_Array (0 .. 33) := (others => 0);
      Buf : Schild_Shake.Byte_Array (0 .. 1007);  --  6 SHAKE128 blocks (336 groups)
      Ctr : Natural := 0;
      Pos : Natural := 0;
      T   : Unsigned_32;
   begin
      Ext (0 .. 31) := Seed;
      Ext (32) := Unsigned_8 (Nonce and 16#FF#);
      Ext (33) := Unsigned_8 (Shift_Right (Nonce, 8));
      Schild_Shake.SHAKE128 (Ext, Buf);
      A := (others => 0);
      while Ctr < 256 and Pos + 3 <= 1008 loop
         T := Unsigned_32 (Buf (Pos))
              or Shift_Left (Unsigned_32 (Buf (Pos + 1)), 8)
              or Shift_Left (Unsigned_32 (Buf (Pos + 2)), 16);
         T := T and 16#7FFFFF#;
         Pos := Pos + 3;
         if T < Unsigned_32 (Q) and Ctr < 256 then
            A (Ctr) := Integer_32 (T);
            Ctr := Ctr + 1;
         end if;
      end loop;
      if Ctr < 256 then
         loop null; end loop;  --  fail-closed
      end if;
   end Poly_Uniform;

   procedure Poly_Uniform_Eta (A : out Poly; Seed : Seed_64; Nonce : Unsigned_16) is
      Ext : Schild_Shake.Byte_Array (0 .. 65) := (others => 0);
      Buf : Schild_Shake.Byte_Array (0 .. 407);  --  3 SHAKE256 blocks (816 candidates)
      Ctr : Natural := 0;
      Pos : Natural := 0;
      T0, T1 : Unsigned_32;
   begin
      Ext (0 .. 63) := Seed;
      Ext (64) := Unsigned_8 (Nonce and 16#FF#);
      Ext (65) := Unsigned_8 (Shift_Right (Nonce, 8));
      Schild_Shake.SHAKE256 (Ext, Buf);
      A := (others => 0);
      while Ctr < 256 and Pos < 408 loop
         T0 := Unsigned_32 (Buf (Pos)) and 16#0F#;
         T1 := Shift_Right (Unsigned_32 (Buf (Pos)), 4);
         Pos := Pos + 1;
         if T0 < 9 and Ctr < 256 then
            A (Ctr) := 4 - Integer_32 (T0);
            Ctr := Ctr + 1;
         end if;
         if T1 < 9 and Ctr < 256 then
            A (Ctr) := 4 - Integer_32 (T1);
            Ctr := Ctr + 1;
         end if;
      end loop;
      if Ctr < 256 then
         loop null; end loop;  --  fail-closed
      end if;
   end Poly_Uniform_Eta;

   procedure Poly_Uniform_Gamma1 (A : out Poly; Seed : Seed_64; Nonce : Unsigned_16) is
      Ext : Schild_Shake.Byte_Array (0 .. 65) := (others => 0);
      Buf : Schild_Shake.Byte_Array (0 .. 679);  --  5 SHAKE256 blocks
   begin
      Ext (0 .. 63) := Seed;
      Ext (64) := Unsigned_8 (Nonce and 16#FF#);
      Ext (65) := Unsigned_8 (Shift_Right (Nonce, 8));
      Schild_Shake.SHAKE256 (Ext, Buf);
      Schild_Mldsa_Pack.Polyz_Unpack (A, Buf (0 .. 639));
   end Poly_Uniform_Gamma1;

   procedure Poly_Challenge (C : out Poly; Seed : Seed_48) is
      Buf : Schild_Shake.Byte_Array (0 .. 1359);  --  10 SHAKE256 blocks (worst case)
      Signs : Unsigned_64 := 0;
      Pos : Natural := 8;
      B : Natural;
   begin
      Schild_Shake.SHAKE256 (Seed, Buf);
      for I in 0 .. 7 loop
         Signs := Signs or Shift_Left (Unsigned_64 (Buf (I)), 8 * I);
      end loop;
      C := (others => 0);
      for I in 256 - TAU .. 255 loop
         loop
            if Pos >= 1360 then
               loop null; end loop;  --  fail-closed (theoretical bound 1233)
            end if;
            B := Natural (Buf (Pos));
            Pos := Pos + 1;
            exit when B <= I;
         end loop;
         C (I) := C (B);
         C (B) := 1 - 2 * Integer_32 (Signs and 1);
         Signs := Shift_Right (Signs, 1);
      end loop;
   end Poly_Challenge;

end Schild_Mldsa_Sample;
