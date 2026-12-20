-- Copyright (C) 2026 Aleksandr Irganov
-- SPDX-License-Identifier: GPL-2.0-only

-- Thin C-visible wrapper around the SPARK parsers (Schild_Net_Core).  The
-- SPARK core is proved at Level 4; this package is SPARK_Mode => Off because
-- the Address -> Byte_Array conversion and the C export are trusted shims.
-- Requirement: GENET-HLR-10 (SPARK parsers wired into the driver).
--
-- Buffer contract: `Frame` points to a fixed 2048-byte buffer; `Len` is the
-- actual received frame length; bytes `Len .. 2047` are garbage and are not
-- observed.  Each export requires `Len >= its protocol minimum`.

with Schild_Net_Core; use Schild_Net_Core;
with Interfaces;      use Interfaces;
with System;

package Schild_Net_Core_C with SPARK_Mode => Off is

   --  Returns 1 when the frame is a valid DHCP OFFER, 0 otherwise.
   function Schild_Parse_Dhcp_Offer
     (Frame : System.Address; Len : Integer; Yiaddr : out IPv4_Address)
     return Integer
     with Export, Convention => C, External_Name => "schild_parse_dhcp_offer",
          Pre => Len >= Dhcp_Min_Len;

   --  Returns 1 when the frame is a valid DNS A-reply, 0 otherwise.  The
   --  caller guarantees the frame's UDP length field (bytes 38..39) is <= Len,
   --  so Extract_Dns_A (Pre: Udp_Len <= Len) never walks past the frame.
   function Schild_Parse_Dns_Reply
     (Frame : System.Address; Len : Integer; Ip : out IPv4_Address)
     return Integer
     with Export, Convention => C, External_Name => "schild_parse_dns_reply",
          Pre => Len >= Dns_Min_Len;

   --  Returns 1 when the frame is a TCP segment, 0 otherwise.
   function Schild_Parse_Tcp
     (Frame : System.Address; Len : Integer;
      Seq, Ack : out Unsigned_32;
      Flags    : out Unsigned_8;
      Dlen     : out Integer;
      Payload_Off : out Integer) return Integer
     with Export, Convention => C, External_Name => "schild_parse_tcp",
          Pre => Len >= Tcp_Min_Len;

   --  First byte of the HTTP body in Frame (0 .. Len-1): one past the first
   --  CR LF CR LF, or 0 when there is none.  Wraps the proved
   --  Schild_Net_Frame.Find_Http_Body_End (GENET-LLR-10.3).
   function Schild_Find_Http_Body_End
     (Frame : System.Address; Len : Integer) return Integer
     with Export, Convention => C, External_Name => "schild_find_http_body_end",
          Pre => Len in 1 .. 2048;

end Schild_Net_Core_C;
