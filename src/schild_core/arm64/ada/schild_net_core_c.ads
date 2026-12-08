-- Copyright (C) 2026 Aleksandr Irganov
-- SPDX-License-Identifier: GPL-2.0-only

-- Thin C-visible wrapper around the SPARK parsers (Schild_Net_Core).  The
-- SPARK core is proved at Level 4; this package is SPARK_Mode => Off because
-- the Address -> Byte_Array conversion and the C export are trusted shims
-- (same trust boundary as the other C-interop declarations).
-- Requirement: GENET-HLR-10 (SPARK parsers wired into the driver).

with Schild_Net_Core; use Schild_Net_Core;
with Interfaces;      use Interfaces;
with System;

package Schild_Net_Core_C with SPARK_Mode => Off is

   --  Returns 1 when the frame is a valid DHCP OFFER, 0 otherwise.
   function Schild_Parse_Dhcp_Offer
     (Frame : System.Address; Yiaddr : out IPv4_Address) return Integer
     with Export, Convention => C, External_Name => "schild_parse_dhcp_offer";

   --  Returns 1 when the frame is a valid DNS A-reply, 0 otherwise.
   function Schild_Parse_Dns_Reply
     (Frame : System.Address; Ip : out IPv4_Address) return Integer
     with Export, Convention => C, External_Name => "schild_parse_dns_reply";

   --  Returns 1 when the frame is a TCP segment, 0 otherwise.
   function Schild_Parse_Tcp
     (Frame : System.Address;
      Seq, Ack : out Unsigned_32;
      Flags    : out Unsigned_8;
      Dlen     : out Integer;
      Payload_Off : out Integer) return Integer
     with Export, Convention => C, External_Name => "schild_parse_tcp";

end Schild_Net_Core_C;
