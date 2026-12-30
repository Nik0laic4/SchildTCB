-- Copyright (C) 2026 Aleksandr Irganov
-- SPDX-License-Identifier: GPL-2.0-only

-- =============================================================================
-- Schild TCB — thin proved glue over Schild_Net_Core (HAL Stage 3, Option A).
--
-- Schild_Net_Core proves byte-level raw parsing (Post => Proto = Frame(23));
-- the *substantive* validation (numeric checksums, Is_For_Us, IHL/total-len)
-- lives here, on top of the byte-level results.  This package is the only
-- place that re-combines the big-endian byte pairs into Unsigned_16/32, so the
-- combination itself is a proved, single-source-of-truth operation.
-- =============================================================================

with Schild_Net_Core; use Schild_Net_Core;
with Interfaces;      use Interfaces;

package Schild_Net_Glue with SPARK_Mode => On is

   --  Combine two big-endian bytes into a 16-bit value.
   function To_U16 (B : U16_Bytes) return Unsigned_16
     with Post => To_U16'Result = (Shift_Left (Unsigned_16 (B (0)), 8)
                                   or Unsigned_16 (B (1)));

   --  Combine a 4-byte IPv4 address (big-endian octets) into a 32-bit value.
   function To_U32 (B : IPv4_Address) return Unsigned_32
     with Post => To_U32'Result = (Shift_Left (Unsigned_32 (B (0)), 24)
                                   or Shift_Left (Unsigned_32 (B (1)), 16)
                                   or Shift_Left (Unsigned_32 (B (2)), 8)
                                   or Unsigned_32 (B (3)));

   --  Combine a 4-byte big-endian field (e.g. a TCP Seq/Ack) into a 32-bit
   --  value.  Same proved combination as To_U32 (IPv4_Address), overloaded for
   --  the crate's U32_Bytes.
   function To_U32 (B : U32_Bytes) return Unsigned_32
     with Post => To_U32'Result = (Shift_Left (Unsigned_32 (B (0)), 24)
                                   or Shift_Left (Unsigned_32 (B (1)), 16)
                                   or Shift_Left (Unsigned_32 (B (2)), 8)
                                   or Unsigned_32 (B (3)));

   --  IP header checksum (RFC 1071) over the 20-byte IPv4 header at
   --  Frame(14..33): sum the ten 16-bit words, fold the carries, and return
   --  the one's complement of the low 16 bits.
   function Ipv4_Checksum (Frame : Byte_Array) return Unsigned_16
     with Pre => Frame'Length >= 34;

   --  Is_For_Us: the parsed destination address equals our own IPv4 address.
   function Ipv4_Is_For_Us (Dst : IPv4_Address; Our_IP : Unsigned_32) return Boolean
     with Post => Ipv4_Is_For_Us'Result = (To_U32 (Dst) = Our_IP);

   --  Ipv4_Header_Valid: the IP header checksum validates (the one's-complement
   --  folded 16-bit sum equals 0). This is the validity PREDICATE callers must
   --  use, not the raw Ipv4_Checksum result (the raw result is the one's
   --  complement of the folded sum, so a valid header yields 0).
   function Ipv4_Header_Valid (Frame : Byte_Array) return Boolean
     with Pre => Frame'Length >= 34,
          Post => Ipv4_Header_Valid'Result = (Ipv4_Checksum (Frame) = 0);

   --  TCP segment length in bytes: the IPv4 total length (Frame 16..17) minus
   --  the IPv4 header length (IHL * 4 = Tcp_Header_Off - 14).
   function Tcp_Seg_Len (Frame : Byte_Array) return Integer is
     (Integer (To_U16 ([Frame (16), Frame (17)])) - (Tcp_Header_Off (Frame) - 14))
   with Pre => Frame'Length >= Tcp_Min_Len;

   --  TCP checksum (RFC 793 pseudo-header + segment, the segment's stored
   --  checksum field included).  Same one's-complement folded style as
   --  Ipv4_Checksum; the pseudo-header is src IP + dst IP + zero/proto 6 + the
   --  TCP length, then the segment bytes are summed as big-endian 16-bit words
   --  (a trailing odd byte is shifted into the high half).
   function Tcp_Checksum (Frame : Byte_Array; Len : Natural) return Unsigned_16
     with Pre => Len >= Tcp_Min_Len
                 and Len <= 2048
                 and Tcp_Seg_Len (Frame) >= 20
                 and Tcp_Header_Off (Frame) + Tcp_Seg_Len (Frame) <= Len;

   --  Tcp_Header_Valid: the TCP checksum validates (the one's-complement
   --  folded 16-bit sum over the pseudo-header + segment equals 0).  This is
   --  the validity PREDICATE callers must use, mirroring Ipv4_Header_Valid.
   function Tcp_Header_Valid (Frame : Byte_Array; Len : Natural) return Boolean
     with Pre => Len >= Tcp_Min_Len
                 and Len <= 2048
                 and Tcp_Seg_Len (Frame) >= 20
                 and Tcp_Header_Off (Frame) + Tcp_Seg_Len (Frame) <= Len,
          Post => Tcp_Header_Valid'Result = (Tcp_Checksum (Frame, Len) = 0);

end Schild_Net_Glue;
