-- Copyright (C) 2026 Aleksandr Irganov
-- SPDX-License-Identifier: GPL-2.0-only

-- GENET proof extension, Phase 2 + P1 (GENET-HLR-14): one's-complement
-- checksums.  The IPv4 header / RFC 1071 internet checksum is the complement
-- of the folded big-endian 16-bit word sum.
with Schild_Net_Bytes; use Schild_Net_Bytes;
with Schild_Net_Core;  use Schild_Net_Core;
with Interfaces;       use Interfaces;

package Schild_Net_Checksum with SPARK_Mode => On is

   --  Number of 16-bit big-endian words addressable in one Byte_Array
   --  (Byte_Index = 0..2047 => 2048 bytes => at most 1024 words).  Bounding N
   --  here keeps 2*N inside the 32-bit machine integer, so the arithmetic in
   --  the Pre below cannot overflow and the provers terminate.
   subtype Word_Count is Natural range 0 .. 1024;

   --  Ghost spec: raw 32-bit sum of N big-endian words at Off (no fold).
   --  An expression function, so its recursive definition is transparent to
   --  the provers (callers can unfold it one step at a time).
   function Raw_Sum_Spec (B : Byte_Array; Off : Byte_Index; N : Word_Count)
     return Unsigned_32
   is
     (if N = 0 then 0
      else Raw_Sum_Spec (B, Off, N - 1)
           + Unsigned_32 (U16_Of (B, Off + 2 * (N - 1))))
   with Ghost,
        Pre => Off + 2 * N <= B'Last + 1,
        Subprogram_Variant => (Decreases => N);

   --  One's-complement fold (double fold, correct for any 32-bit sum).
   --  Expression function so clients (and the KAT) can unfold it; the second
   --  fold clears the carry the first fold can leave above bit 15.
   function Fold (S : Unsigned_32) return Unsigned_16 is
     (Unsigned_16
       ((((S and 16#FFFF#) + Shift_Right (S, 16)) and 16#FFFF#)
        + Shift_Right ((S and 16#FFFF#) + Shift_Right (S, 16), 16)
        and 16#FFFF#))
   with Post => Unsigned_32 (Fold'Result) <= 16#FFFF#;

   --  Checksum: complement of the folded sum over N words (2*N bytes).
   function Checksum (B : Byte_Array; Off : Byte_Index; N : Word_Count)
     return Unsigned_16
     with Pre  => Off + 2 * N <= B'Last + 1,
          Post => Checksum'Result = not Fold (Raw_Sum_Spec (B, Off, N));

   --  IPv4 header checksum over the fixed 20-byte header (10 words).
   function Ipv4_Header_Checksum (B : Byte_Array) return Unsigned_16
     with Pre  => B'Last >= 19,
          Post => Ipv4_Header_Checksum'Result = Checksum (B, 0, 10);

   ---------------------------------------------------------------------------
   --  P1: RFC 1071 internet checksum (one's complement of the folded 16-bit
   --  big-endian word sum, with an odd trailing byte shifted into the high
   --  half).  Mirrors genet.c:internet_checksum / net_test.c:csum16.
   ---------------------------------------------------------------------------

   --  Byte length of a (possibly empty) slice of Byte_Array.  Bounding Len
   --  keeps Off + Len inside the 32-bit machine integer.
   subtype Inet_Len is Natural range 0 .. 2048;

   --  Ghost: one's-complement sum over B (Off .. Off + Len - 1).  Words are
   --  big-endian pairs taken from the front; a single odd trailing byte is
   --  shifted into the high half (low half zero).  Expression function, so
   --  the recursive definition is transparent to the provers; the explicit
   --  Len = 2 base case avoids Off + 2 overflowing one past the last byte.
   function Inet_Sum_Spec (B : Byte_Array; Off : Byte_Index; Len : Inet_Len)
     return Unsigned_32
   is
     (if Len = 0 then 0
      elsif Len = 1 then Shift_Left (Unsigned_32 (B (Off)), 8)
      elsif Len = 2 then Unsigned_32 (U16_Of (B, Off))
      else Unsigned_32 (U16_Of (B, Off)) + Inet_Sum_Spec (B, Off + 2, Len - 2))
   with Ghost,
        Pre => Off + Len <= B'Last + 1,
        Subprogram_Variant => (Decreases => Len);

   --  RFC 1071 internet checksum over B (First .. Last).  Empty (First > Last)
   --  is the one's complement of zero.
   function Checksum_Inet (B : Byte_Array; First, Last : Byte_Index)
     return Unsigned_16
   with Post => (if First <= Last
                 then Checksum_Inet'Result =
                        not Fold (Inet_Sum_Spec (B, First, Last - First + 1))
                 else Checksum_Inet'Result = not Fold (0));

   ---------------------------------------------------------------------------
   --  TCP/UDP pseudo-header checksum (RFC 768/1071): the 12-byte pseudo-header
   --  (src IP + dst IP + zero + proto + length) summed with the transport
   --  segment (whose checksum field is zeroed by the caller).
   ---------------------------------------------------------------------------

   --  Ghost: 32-bit sum of pseudo-header + transport segment Payload.
   function Pseudo_Sum_Spec
     (Src_Ip, Dst_Ip : IPv4_Address;
      Proto : Unsigned_8;
      Payload : Byte_Array;
      First, Last : Byte_Index) return Unsigned_32
   is
     (Unsigned_32 (Shift_Left (Unsigned_16 (Src_Ip (0)), 8)
                   or Unsigned_16 (Src_Ip (1)))
      + Unsigned_32 (Shift_Left (Unsigned_16 (Src_Ip (2)), 8)
                     or Unsigned_16 (Src_Ip (3)))
      + Unsigned_32 (Shift_Left (Unsigned_16 (Dst_Ip (0)), 8)
                     or Unsigned_16 (Dst_Ip (1)))
      + Unsigned_32 (Shift_Left (Unsigned_16 (Dst_Ip (2)), 8)
                     or Unsigned_16 (Dst_Ip (3)))
      + Unsigned_32 (Proto)
      + Unsigned_32 (Last - First + 1)
      + Inet_Sum_Spec (Payload, First, Last - First + 1))
   with Ghost, Pre => First <= Last + 1;

   --  RFC 768/1071 checksum over the pseudo-header + transport segment.
   function Checksum_Pseudo
     (Src_Ip, Dst_Ip : IPv4_Address;
      Proto : Unsigned_8;
      Payload : Byte_Array;
      First, Last : Byte_Index) return Unsigned_16
   with Pre  => First <= Last + 1,
        Post => Checksum_Pseudo'Result =
                  not Fold (Pseudo_Sum_Spec
                              (Src_Ip, Dst_Ip, Proto, Payload, First, Last));

end Schild_Net_Checksum;
