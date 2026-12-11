-- Copyright (C) 2026 Aleksandr Irganov
-- SPDX-License-Identifier: GPL-2.0-only

-- =============================================================================
-- Known-answer test (KAT) for Schild_Shake (SHAKE128 / SHAKE256 / SHA3-256).
--
--   * FIPS 202 SHA3-256 vectors: "" , "abc", and the 448-bit "abcdbcde...pq"
--   * FIPS 202 SHAKE128("", 256 bits) and SHAKE256("", 512 bits)
--
-- Host-side program (native runtime): run via run_shake_kat.sh. Exits with a
-- non-zero status if any vector mismatches.
-- =============================================================================

with Ada.Command_Line;
with Ada.Text_IO;
with Schild_Shake; use Schild_Shake;

procedure Shake_Kat is

   Failures : Natural := 0;

   Hex : constant String := "0123456789abcdef";

   -----------
   -- To_Hex --
   -----------
   function To_Hex (B : Byte_Array) return String is
      S : String (1 .. 2 * B'Length);
      J : Natural := 1;
   begin
      for I in B'Range loop
         declare
            V : constant Natural := Natural (B (I));
         begin
            S (J)     := Hex (V / 16 + 1);
            S (J + 1) := Hex (V mod 16 + 1);
            J := J + 2;
         end;
      end loop;
      return S;
   end To_Hex;

   -----------
   -- Check --
   -----------
   procedure Check (Name : String; Got : Byte_Array; Expected : String) is
   begin
      if To_Hex (Got) = Expected then
         Ada.Text_IO.Put_Line ("PASS  " & Name);
      else
         Failures := Failures + 1;
         Ada.Text_IO.Put_Line ("FAIL  " & Name);
         Ada.Text_IO.Put_Line ("  got:      " & To_Hex (Got));
         Ada.Text_IO.Put_Line ("  expected: " & Expected);
      end if;
   end Check;

   Empty : constant Byte_Array (0 .. -1) := (others => 0);
   Abc   : constant Byte_Array := (16#61#, 16#62#, 16#63#);
   Long  : constant Byte_Array :=
     (16#61#,16#62#,16#63#,16#64#,16#62#,16#63#,16#64#,16#65#,
      16#63#,16#64#,16#65#,16#66#,16#64#,16#65#,16#66#,16#67#,
      16#65#,16#66#,16#67#,16#68#,16#66#,16#67#,16#68#,16#69#,
      16#67#,16#68#,16#69#,16#6a#,16#68#,16#69#,16#6a#,16#6b#,
      16#69#,16#6a#,16#6b#,16#6c#,16#6a#,16#6b#,16#6c#,16#6d#,
      16#6b#,16#6c#,16#6d#,16#6e#,16#6c#,16#6d#,16#6e#,16#6f#,
      16#6d#,16#6e#,16#6f#,16#70#,16#6e#,16#6f#,16#70#,16#71#);

   Out32 : Byte_Array (0 .. 31);
   Out64 : Byte_Array (0 .. 63);
begin
   Check ("SHA3-256 empty",
          SHA3_256 (Empty),
          "a7ffc6f8bf1ed76651c14756a061d662f580ff4de43b49fa82d80a4b80f8434a");
   Check ("SHA3-256 abc",
          SHA3_256 (Abc),
          "3a985da74fe225b2045c172d6bd390bd855f086e3e9d525b46bfe24511431532");
   Check ("SHA3-256 448-bit",
          SHA3_256 (Long),
          "41c0dba2a9d6240849100376a8235e2c82e1b9998a999e21db32dd97496d3376");

   SHAKE128 (Empty, Out32);
   Check ("SHAKE128 empty 256 bits", Out32,
          "7f9c2ba4e88f827d616045507605853ed73b8093f6efbc88eb1a6eacfa66ef26");

   SHAKE256 (Empty, Out64);
   Check ("SHAKE256 empty 512 bits", Out64,
          "46b9dd2b0ba88d13233b3feb743eeb243fcd52ea62b81b82b50c27646ed5762f"
        & "d75dc4ddd8c0f200cb05019d67b592f6fc821c49479ab48640292eacb3b7c4be");

   if Failures = 0 then
      Ada.Text_IO.Put_Line ("All SHAKE/SHA3 KAT vectors passed.");
   else
      Ada.Text_IO.Put_Line (Natural'Image (Failures) & " KAT vector(s) FAILED.");
      Ada.Command_Line.Set_Exit_Status (1);
   end if;
end Shake_Kat;
