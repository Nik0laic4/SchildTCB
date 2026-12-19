-- Copyright (C) 2026 Aleksandr Irganov
-- SPDX-License-Identifier: GPL-2.0-only

-- GENET SPARK extension: Ethernet frame classification + HTTP CRLF scan.
-- Requirement: GENET-HLR-10 (SPARK-верификация протокольной логики).
--   GENET-LLR-10.2: MAC/frame classification (Is_Broadcast, Is_Multicast,
--                   Ether_Type).
--   GENET-LLR-10.3: HTTP header/body boundary scan (Find_Http_Body_End).
with Schild_Net_Bytes; use Schild_Net_Bytes;
with Schild_Net_Core;  use Schild_Net_Core;
with Interfaces;       use Interfaces;

package Schild_Net_Frame with SPARK_Mode => On is

   ----------------------------------------------------------------------------
   --  P3 (GENET-LLR-10.2): frame / MAC classification
   ----------------------------------------------------------------------------

   --  Broadcast MAC: all six octets are 0xFF.
   function Is_Broadcast (M : Mac_Address) return Boolean is
     (M (0) = 16#FF# and M (1) = 16#FF# and M (2) = 16#FF#
      and M (3) = 16#FF# and M (4) = 16#FF# and M (5) = 16#FF#)
   with Post => Is_Broadcast'Result =
                  (M (0) = 16#FF# and M (1) = 16#FF# and M (2) = 16#FF#
                   and M (3) = 16#FF# and M (4) = 16#FF# and M (5) = 16#FF#);

   --  Multicast MAC: I/G group bit (LSB of first octet) set, but not the
   --  broadcast address (FF:FF:FF:FF:FF:FF has its group bit set too).
   function Is_Multicast (M : Mac_Address) return Boolean is
     ((M (0) and 16#01#) = 16#01# and not Is_Broadcast (M))
   with Post => Is_Multicast'Result =
                  ((M (0) and 16#01#) = 16#01# and not Is_Broadcast (M));

   --  EtherType field (big-endian) at bytes 12..13 of an Ethernet frame.
   function Ether_Type (B : Byte_Array; Len : Natural) return Unsigned_16 is
     (U16_Of (B, 12))
   with Pre  => Len >= 14,
        Post => Ether_Type'Result = U16_Of (B, 12);

   ----------------------------------------------------------------------------
   --  P4 (GENET-LLR-10.3): HTTP header/body boundary scan
   ----------------------------------------------------------------------------

   --  Sentinel returned by Find_Http_Body_End when no CRLFCRLF is found.
   Not_Found : constant Natural := 0;

   --  True iff B (I .. I + 3) is CR LF CR LF (end of the HTTP header block).
   function CRLF_At (B : Byte_Array; I : Byte_Index) return Boolean is
     (B (I) = 16#0D# and B (I + 1) = 16#0A#
      and B (I + 2) = 16#0D# and B (I + 3) = 16#0A#)
   with Pre => I + 3 <= B'Last;

   --  First byte of the HTTP body: one past the first CR LF CR LF in
   --  B (Off .. Max), or Not_Found when there is none.
   function Find_Http_Body_End (B : Byte_Array; Off, Max : Byte_Index)
     return Natural
   with Post =>
     (if Find_Http_Body_End'Result = Not_Found then
         (for all I in Off .. Max - 3 => not CRLF_At (B, I))
      else
         (Find_Http_Body_End'Result in Off + 4 .. Max + 1
          and then CRLF_At (B, Find_Http_Body_End'Result - 4)
          and then (for all I in Off .. Find_Http_Body_End'Result - 5 =>
                      not CRLF_At (B, I))));

end Schild_Net_Frame;
