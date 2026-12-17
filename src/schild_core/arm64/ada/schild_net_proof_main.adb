-- Copyright (C) 2026 Aleksandr Irganov
-- SPDX-License-Identifier: GPL-2.0-only

-- GENET proof extension, Phase 0: proof driver.  Withs the new packages and
-- calls their functions with satisfied Pre so gnatprove pulls them into the
-- Level-4 closure (the parsers are already proved; this adds the new units).
with Schild_Net_Bytes; use Schild_Net_Bytes;
with Schild_Net_Core;  use Schild_Net_Core;
with Interfaces;       use Interfaces;
with Schild_Net_Checksum; use Schild_Net_Checksum;

procedure Schild_Net_Proof_Main with SPARK_Mode => On is
   B : Byte_Array := (others => 0);
begin
   B (0) := 16#01#; B (1) := 16#02#;
   pragma Assert (U16_Of (B, 0) = 16#0102#);
   B (0) := 16#01#; B (1) := 16#02#; B (2) := 16#03#; B (3) := 16#04#;
   pragma Assert (U32_Of (B, 0) = 16#01020304#);
   Put_U16 (B, 0, 16#0102#);
   pragma Assert (B (0) = 16#01# and B (1) = 16#02#);
   declare
      I : IPv4_Header := Parse_Ipv4 (B);
   begin
      pragma Assert (I.Proto = B (23));
   end;
   declare
      Cs : Unsigned_16 := Ipv4_Header_Checksum (B);
   begin
      pragma Assert (Cs = Checksum (B, 0, 10));
   end;
end Schild_Net_Proof_Main;
