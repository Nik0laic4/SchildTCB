-- Copyright (C) 2026 Aleksandr Irganov
-- SPDX-License-Identifier: GPL-2.0-only

-- Schild TCB Stage 7.9: Minimal UDP handler (RFC 768).
--
-- Parses the 8-byte UDP header (source port, destination port, length) and
-- validates the length field against the received buffer.  The UDP checksum is
-- not validated here (IPv4 UDP checksum is optional and may be 0); the length
-- is the honest reachability guard the datagram payload uses.

with Interfaces;       use Interfaces;
with Schild_Net_Types; use Schild_Net_Types;

package Schild_Udp_Handler with
  SPARK_Mode => On
is

   type Port_Number_Type is new Interfaces.Unsigned_16;

   type Udp_Header_Passport is record
      Source_Port : Port_Number_Type := 0;
      Dest_Port   : Port_Number_Type := 0;
      Length_Ok   : Boolean := False;
   end record;

   --  Parse a UDP datagram from Raw_Buffer (at least 8 bytes: the header).
   --  Success is True only when the UDP length field is sane (>= 8 and within
   --  the buffer); Length_Ok mirrors that validation in the passport.
   procedure Process_Udp_Datagram
     (Raw_Buffer : in     Byte_Array;
      Passport   :    out Udp_Header_Passport;
      Success    :    out Boolean)
   with Pre  => Raw_Buffer'Length >= 8,
        Post => (if Success then Passport.Length_Ok);

end Schild_Udp_Handler;
