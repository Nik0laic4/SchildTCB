-- Copyright (C) 2026 Aleksandr Irganov
-- SPDX-License-Identifier: GPL-2.0-only

pragma Spark_Mode (On);

package body Schild_Keccak_1600 is

   --  Round constants (FIPS 202 §3.2.5).
   RC : constant array (Natural range 0 .. 23) of U64 :=
     (16#0000000000000001#, 16#0000000000008082#, 16#800000000000808A#,
      16#8000000080008000#, 16#000000000000808B#, 16#0000000080000001#,
      16#8000000080008081#, 16#8000000000008009#, 16#000000000000008A#,
      16#0000000000000088#, 16#0000000080008009#, 16#000000008000000A#,
      16#000000008000808B#, 16#800000000000008B#, 16#8000000000008089#,
      16#8000000000008003#, 16#8000000000008002#, 16#8000000000000080#,
      16#000000000000800A#, 16#800000008000000A#, 16#8000000080008081#,
      16#8000000000008080#, 16#0000000080000001#, 16#8000000080008008#);

   --  Rotation offsets r[x,y] (FIPS 202 §3.2.2).
   R : constant array (Lane_Index, Lane_Index) of Natural :=
     ((0, 36, 3, 41, 18),
      (1, 44, 10, 45, 2),
      (62, 6, 43, 15, 61),
      (28, 55, 25, 21, 56),
      (27, 20, 39, 8, 14));

   --  Rotate left by N bits (mod 64).
   function ROT (X : U64; N : Natural) return U64 is
      NN : constant Natural := N mod 64;
   begin
      if NN = 0 then
         return X;
      end if;
      return Shift_Left (X, NN) or Shift_Right (X, 64 - NN);
   end ROT;

   procedure Permute (State : in out State_Type) is
      C, D : array (Lane_Index) of U64;
      B    : State_Type := (others => (others => 0));
   begin
      for Round in 0 .. 23 loop
         --  theta step: column parity + diffusion
         for X in Lane_Index loop
            C (X) := State (X, 0) xor State (X, 1) xor State (X, 2)
                       xor State (X, 3) xor State (X, 4);
         end loop;
         for X in Lane_Index loop
            D (X) := C (X - 1) xor ROT (C (X + 1), 1);
         end loop;
         for X in Lane_Index loop
            for Y in Lane_Index loop
               State (X, Y) := State (X, Y) xor D (X);
            end loop;
         end loop;

         --  rho and pi steps: rotate lanes and permute positions
         for X in Lane_Index loop
            for Y in Lane_Index loop
               B (Y, 2 * X + 3 * Y) := ROT (State (X, Y), R (X, Y));
            end loop;
         end loop;

         --  chi step: nonlinear mixing
         for X in Lane_Index loop
            for Y in Lane_Index loop
               State (X, Y) := B (X, Y) xor
                 ((not B (X + 1, Y)) and B (X + 2, Y));
            end loop;
         end loop;

         --  iota step: round constant into lane (0,0)
         State (0, 0) := State (0, 0) xor RC (Round);
      end loop;
   end Permute;

end Schild_Keccak_1600;
