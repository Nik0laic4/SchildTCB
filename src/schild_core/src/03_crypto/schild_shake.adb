-- Copyright (C) 2026 Aleksandr Irganov
-- SPDX-License-Identifier: GPL-2.0-only

pragma Spark_Mode (On);

package body Schild_Shake is

   --  Domain separation bytes (FIPS 202): 0x06 = SHA3, 0x1F = SHAKE.
   Domain_SHA3  : constant U8 := 16#06#;
   Domain_SHAKE : constant U8 := 16#1F#;

   --  XOR byte I of the flat byte string into the 5x5 state (lane = I/8,
   --  little-endian byte position within the lane = I mod 8).
   procedure Xor_Byte (S : in out State_Type; I : Natural; V : U8) is
      L : constant Natural    := I / 8;
      X : constant Lane_Index := Lane_Index (L mod 5);
      Y : constant Lane_Index := Lane_Index (L / 5);
      B : constant Natural    := (I mod 8) * 8;
   begin
      S (X, Y) := S (X, Y) xor Shift_Left (U64 (V), B);
   end Xor_Byte;

   --  Read byte I of the flat byte string from the 5x5 state.
   function Get_Byte (S : State_Type; I : Natural) return U8 is
      L : constant Natural    := I / 8;
      X : constant Lane_Index := Lane_Index (L mod 5);
      Y : constant Lane_Index := Lane_Index (L / 5);
      B : constant Natural    := (I mod 8) * 8;
   begin
      return U8 (Shift_Right (S (X, Y), B) and 16#FF#);
   end Get_Byte;

   --  The sponge: absorb Data with pad10*1 (domain suffix), then squeeze
   --  Output'Length bytes.
   procedure Sponge
     (Data    : Byte_Array;
      Rate    : Natural;
      Domain  : U8;
      Output  : out Byte_Array)
   is
      State : State_Type := (others => (others => 0));
      Block : Byte_Array (0 .. Max_Rate - 1) := (others => 0);
      Pos   : Natural := 0;

      procedure Absorb_Block is
      begin
         for I in 0 .. Rate - 1 loop
            Xor_Byte (State, I, Block (I));
         end loop;
         Permute (State);
      end Absorb_Block;

      Block_Idx : Natural := 0;
   begin
      --  Absorb full rate-blocks.
      for I in Data'Range loop
         pragma Loop_Invariant (Pos < Rate);
         Block (Pos) := Data (I);
         Pos := Pos + 1;
         if Pos = Rate then
            Absorb_Block;
            Block := (others => 0);
            Pos := 0;
         end if;
      end loop;

      --  pad10*1: domain at the current position, final 0x80 at the last byte
      --  of the rate (XOR so the domain/0x80 collision edge case is handled).
      Block (Pos) := Domain;
      Block (Rate - 1) := Block (Rate - 1) xor 16#80#;
      Absorb_Block;

      --  Squeeze Output'Length bytes.
      for I in Output'Range loop
         pragma Loop_Invariant (Block_Idx <= Rate);
         if Block_Idx = Rate then
            Permute (State);
            Block_Idx := 0;
         end if;
         Output (I) := Get_Byte (State, Block_Idx);
         Block_Idx := Block_Idx + 1;
      end loop;
   end Sponge;

   function SHA3_256 (Data : Byte_Array) return Digest_32 is
      D : Digest_32;
   begin
      Sponge (Data, Rate_256, Domain_SHA3, D);
      return D;
   end SHA3_256;

   function SHA3_512 (Data : Byte_Array) return Digest_64 is
      D : Digest_64;
   begin
      Sponge (Data, 72, Domain_SHA3, D);   --  SHA3-512 rate = 72 bytes
      return D;
   end SHA3_512;

   procedure SHAKE128 (Data : Byte_Array; Output : out Byte_Array) is
   begin
      Sponge (Data, Rate_128, Domain_SHAKE, Output);
   end SHAKE128;

   procedure SHAKE256 (Data : Byte_Array; Output : out Byte_Array) is
   begin
      Sponge (Data, Rate_256, Domain_SHAKE, Output);
   end SHAKE256;

end Schild_Shake;
