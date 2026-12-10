-- Copyright (C) 2026 Aleksandr Irganov
-- SPDX-License-Identifier: GPL-2.0-only

with System.Address_To_Access_Conversions;

package body Schild_Sha256_C with SPARK_Mode => Off is

   --  Upper bound on the message length (>= TAR_BUF_SIZE = 22 MiB).  The
   --  Address -> constrained-subtype conversion needs a definite size.
   Max : constant := 24 * 1024 * 1024;

   procedure Schild_Sha256 (Data : System.Address; Len : Integer; Hash : System.Address) is
      subtype Buf is Byte_Array (0 .. Max - 1);
      package Cvt      is new System.Address_To_Access_Conversions (Buf);
      package Hash_Cvt is new System.Address_To_Access_Conversions (SHA256_Hash);
      D : SHA256_Hash := SHA256 (Cvt.To_Pointer (Data).all (0 .. Len - 1));
   begin
      Hash_Cvt.To_Pointer (Hash).all := D;
   end Schild_Sha256;

end Schild_Sha256_C;
