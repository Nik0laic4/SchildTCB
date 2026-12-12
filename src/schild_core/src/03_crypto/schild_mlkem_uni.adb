-- Copyright (C) 2026 Aleksandr Irganov
-- SPDX-License-Identifier: GPL-2.0-only

pragma Spark_Mode (Off);  --  trusted seam: SHAKE128 + rejection-sampling retry

with Interfaces; use Interfaces;

package body Schild_Mlkem_Uni is

   procedure Poly_Uniform (Seed : Seed_32; R : out Poly) is
      --  5 SHAKE128 rate blocks = 840 bytes = 280 three-byte groups (560
      --  candidates).  With the ~81% acceptance rate this yields ~455 accepted
      --  coefficients — far more than 256 — so a single buffer is always
      --  sufficient in practice; the Kyber reference would re-squeeze if it
      --  ever fell short (probability ~1e-50).
      Buf : Byte_Array (0 .. 839);
      Ctr : Natural := 0;
      Pos : Natural := 0;
      V0  : U16;
      V1  : U16;
   begin
      SHAKE128 (Seed, Buf);
      R := (others => 0);

      while Ctr < 256 and Pos + 3 <= 840 loop
         V0 := (U16 (Buf (Pos))
                 or Shift_Left (U16 (Buf (Pos + 1)), 8)) and 16#FFF#;
         V1 := (Shift_Right (U16 (Buf (Pos + 1)), 4)
                 or Shift_Left (U16 (Buf (Pos + 2)), 4)) and 16#FFF#;
         Pos := Pos + 3;

         if V0 < 3329 and Ctr < 256 then
            R (Ctr) := Coeff (I32 (V0));
            Ctr := Ctr + 1;
         end if;

         if V1 < 3329 and Ctr < 256 then
            R (Ctr) := Coeff (I32 (V1));
            Ctr := Ctr + 1;
         end if;
      end loop;

      if Ctr < 256 then
         --  fail-closed: XOF window yielded < 256 coefficients (~1e-100).
         --  Hang rather than emit a zero-padded polynomial (an explicit
         --  `raise` would need the GNAT rcheck helper absent from the
         --  bare-metal runtime).
         loop null; end loop;
      end if;
   end Poly_Uniform;

end Schild_Mlkem_Uni;
