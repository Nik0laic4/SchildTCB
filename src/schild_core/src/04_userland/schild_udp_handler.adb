-- Copyright (C) 2026 Aleksandr Irganov
-- SPDX-License-Identifier: GPL-2.0-only

package body Schild_Udp_Handler with
  SPARK_Mode => On
is

   procedure Process_Udp_Datagram
     (Raw_Buffer : in     Byte_Array;
      Passport   :    out Udp_Header_Passport;
      Success    :    out Boolean)
   is
      Src_Port   : Unsigned_16;
      Dst_Port   : Unsigned_16;
      Udp_Length : Unsigned_16;
   begin
      --  Parse the 8-byte UDP header (RFC 768): source port, destination
      --  port, length (header + payload), checksum (bytes 6..7, ignored — the
      --  IPv4 UDP checksum is optional and may be zero).
      Src_Port := Shift_Left (Unsigned_16 (Raw_Buffer (Raw_Buffer'First)), 8)
                  or Unsigned_16 (Raw_Buffer (Raw_Buffer'First + 1));
      Dst_Port := Shift_Left (Unsigned_16 (Raw_Buffer (Raw_Buffer'First + 2)), 8)
                  or Unsigned_16 (Raw_Buffer (Raw_Buffer'First + 3));
      Udp_Length := Shift_Left (Unsigned_16 (Raw_Buffer (Raw_Buffer'First + 4)), 8)
                    or Unsigned_16 (Raw_Buffer (Raw_Buffer'First + 5));

      Passport.Source_Port := Port_Number_Type (Src_Port);
      Passport.Dest_Port   := Port_Number_Type (Dst_Port);

      --  A sane UDP length is at least the 8-byte header and fits the buffer.
      Passport.Length_Ok := Udp_Length >= 8
                            and Unsigned_32 (Udp_Length) <= Unsigned_32 (Raw_Buffer'Length);
      Success := Passport.Length_Ok;
   end Process_Udp_Datagram;

end Schild_Udp_Handler;
