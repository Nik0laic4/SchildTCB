-- Copyright (C) 2026 Aleksandr Irganov
-- SPDX-License-Identifier: GPL-2.0-only

pragma Spark_Mode (On);

package body Schild_Mlkem_Sym is

   procedure PRF (Key : Seed_32; Nonce : U8; Output : out Byte_Array) is
      Ext : Byte_Array (0 .. 32) := (others => 0);
   begin
      Ext (0 .. 31) := Key;
      Ext (32) := Nonce;
      SHAKE256 (Ext, Output);
   end PRF;

   procedure XOF (Seed : Seed_32; X, Y : U8; Output : out Byte_Array) is
      Ext : Byte_Array (0 .. 33) := (others => 0);
   begin
      Ext (0 .. 31) := Seed;
      Ext (32) := X;
      Ext (33) := Y;
      SHAKE128 (Ext, Output);
   end XOF;

end Schild_Mlkem_Sym;
