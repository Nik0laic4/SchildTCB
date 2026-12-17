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
   declare
      --  GENET-HLR-14 KAT: known-good 20-byte IPv4 header (total_len 20, ICMP,
      --  src 10.0.2.15, dst 10.0.2.2) whose stored header checksum is 0x62D8,
      --  so the RFC 1071 internet checksum over the whole header is zero
      --  (mirrors proto_test.c:test_checksum -> csum16(header) == 0).
      H : Byte_Array := (others => 0);
   begin
      H (0)  := 16#45#; H (1)  := 16#00#; H (2)  := 16#00#; H (3)  := 16#14#;
      H (4)  := 16#00#; H (5)  := 16#01#; H (6)  := 16#00#; H (7)  := 16#00#;
      H (8)  := 16#40#; H (9)  := 16#01#; H (10) := 16#62#; H (11) := 16#D8#;
      H (12) := 16#0A#; H (13) := 16#00#; H (14) := 16#02#; H (15) := 16#0F#;
      H (16) := 16#0A#; H (17) := 16#00#; H (18) := 16#02#; H (19) := 16#02#;
      --  Unfold the ghost sum one word at a time so each VC stays small.
      pragma Assert (Inet_Sum_Spec (H, 18, 2)  = 16#0202#);
      pragma Assert (Inet_Sum_Spec (H, 16, 4)  = 16#0C02#);
      pragma Assert (Inet_Sum_Spec (H, 14, 6)  = 16#0E11#);
      pragma Assert (Inet_Sum_Spec (H, 12, 8)  = 16#1811#);
      pragma Assert (Inet_Sum_Spec (H, 10, 10) = 16#7AE9#);
      pragma Assert (Inet_Sum_Spec (H, 8, 12)  = 16#BAEA#);
      pragma Assert (Inet_Sum_Spec (H, 6, 14)  = 16#BAEA#);
      pragma Assert (Inet_Sum_Spec (H, 4, 16)  = 16#BAEB#);
      pragma Assert (Inet_Sum_Spec (H, 2, 18)  = 16#BAFF#);
      pragma Assert (Inet_Sum_Spec (H, 0, 20)  = 16#FFFF#);
      pragma Assert (Checksum_Inet (H, 0, 19) = 0);
   end;
end Schild_Net_Proof_Main;
