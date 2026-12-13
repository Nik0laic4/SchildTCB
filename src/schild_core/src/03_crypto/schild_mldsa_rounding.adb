-- Copyright (C) 2026 Aleksandr Irganov
-- SPDX-License-Identifier: GPL-2.0-only

pragma Spark_Mode (On);

package body Schild_Mldsa_Rounding is

   Q : constant Integer_32 := Schild_Mldsa_Reduce.Q;

   procedure Power2Round (A0, A1 : out Integer_32; A : Integer_32) is
   begin
      A1 := (A + 4095) / 8192;   --  (A + 2^(D-1) - 1) >> D
      A0 := A - A1 * 8192;       --  A - (A1 << D)
   end Power2Round;

   procedure Decompose (A0, A1 : out Integer_32; A : Integer_32) is
      T : Integer_32 := (A + 127) / 128;     --  >> 7
   begin
      T  := (T * 1025 + 2097152) / 4194304;  --  >> 22
      T  := T mod 16;                        --  & 15
      A0 := A - T * 2 * GAMMA2;
      if A0 > (Q - 1) / 2 then
         A0 := A0 - Q;
      end if;
      A1 := T;
   end Decompose;

   function Make_Hint (A0, A1 : Integer_32) return Integer_32 is
   begin
      if A0 > GAMMA2 or A0 < -GAMMA2 or (A0 = -GAMMA2 and A1 /= 0) then
         return 1;
      else
         return 0;
      end if;
   end Make_Hint;

   function Use_Hint (A : Integer_32; Hint : Integer_32) return Integer_32 is
      A0 : Integer_32;
      A1 : Integer_32;
   begin
      Decompose (A0, A1, A);
      if Hint = 0 then
         return A1;
      elsif A0 > 0 then
         return (A1 + 1) mod 16;
      else
         return (A1 - 1) mod 16;
      end if;
   end Use_Hint;

end Schild_Mldsa_Rounding;
