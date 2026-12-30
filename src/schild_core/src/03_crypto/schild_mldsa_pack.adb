-- Copyright (C) 2026 Aleksandr Irganov
-- SPDX-License-Identifier: GPL-2.0-only

pragma Spark_Mode (On);

package body Schild_Mldsa_Pack is

   function To8 (X : Unsigned_32) return Unsigned_8 is (Unsigned_8 (X and 16#FF#));

   procedure Polyeta_Pack (R : out Buf_Eta; A : Poly) is
      T0, T1 : Unsigned_32;
   begin
      for I in 0 .. 127 loop
         T0 := Unsigned_32 (ETA - A (2 * I));
         T1 := Unsigned_32 (ETA - A (2 * I + 1));
         R (I) := To8 (T0 or Shift_Left (T1, 4));
      end loop;
   end Polyeta_Pack;

   procedure Polyeta_Unpack (R : out Poly; A : Buf_Eta) is
   begin
      R := (others => 0);
      for I in 0 .. 127 loop
         R (2 * I)     := ETA - Integer_32 (A (I) and 16#0F#);
         R (2 * I + 1) := ETA - Integer_32 (Shift_Right (A (I), 4));
      end loop;
   end Polyeta_Unpack;

   procedure Polyt1_Pack (R : out Buf_T1; A : Poly) is
   begin
      R := (others => 0);
      for I in 0 .. 63 loop
         R (5 * I)     := To8 (Unsigned_32 (A (4 * I)));
         R (5 * I + 1) := To8 (Shift_Right (Unsigned_32 (A (4 * I)), 8)
                               or Shift_Left (Unsigned_32 (A (4 * I + 1)), 2));
         R (5 * I + 2) := To8 (Shift_Right (Unsigned_32 (A (4 * I + 1)), 6)
                               or Shift_Left (Unsigned_32 (A (4 * I + 2)), 4));
         R (5 * I + 3) := To8 (Shift_Right (Unsigned_32 (A (4 * I + 2)), 4)
                               or Shift_Left (Unsigned_32 (A (4 * I + 3)), 6));
         R (5 * I + 4) := To8 (Shift_Right (Unsigned_32 (A (4 * I + 3)), 2));
      end loop;
   end Polyt1_Pack;

   procedure Polyt1_Unpack (R : out Poly; A : Buf_T1) is
   begin
      R := (others => 0);
      for I in 0 .. 63 loop
         R (4 * I)     := Integer_32 ((Unsigned_32 (A (5 * I))
                                        or Shift_Left (Unsigned_32 (A (5 * I + 1)), 8)) and 16#3FF#);
         R (4 * I + 1) := Integer_32 ((Shift_Right (Unsigned_32 (A (5 * I + 1)), 2)
                                        or Shift_Left (Unsigned_32 (A (5 * I + 2)), 6)) and 16#3FF#);
         R (4 * I + 2) := Integer_32 ((Shift_Right (Unsigned_32 (A (5 * I + 2)), 4)
                                        or Shift_Left (Unsigned_32 (A (5 * I + 3)), 4)) and 16#3FF#);
         R (4 * I + 3) := Integer_32 ((Shift_Right (Unsigned_32 (A (5 * I + 3)), 6)
                                        or Shift_Left (Unsigned_32 (A (5 * I + 4)), 2)) and 16#3FF#);
      end loop;
   end Polyt1_Unpack;

   procedure Polyt0_Pack (R : out Buf_T0; A : Poly) is
      T : array (0 .. 7) of Unsigned_32;
   begin
      R := (others => 0);
      for I in 0 .. 31 loop
         for J in 0 .. 7 loop
            T (J) := Unsigned_32 (Integer_32 (2**12) - A (8 * I + J));
         end loop;
         R (13 * I)     := To8 (T (0));
         R (13 * I + 1) := To8 (Shift_Right (T (0), 8) or Shift_Left (T (1), 5));
         R (13 * I + 2) := To8 (Shift_Right (T (1), 3));
         R (13 * I + 3) := To8 (Shift_Right (T (1), 11) or Shift_Left (T (2), 2));
         R (13 * I + 4) := To8 (Shift_Right (T (2), 6) or Shift_Left (T (3), 7));
         R (13 * I + 5) := To8 (Shift_Right (T (3), 1));
         R (13 * I + 6) := To8 (Shift_Right (T (3), 9) or Shift_Left (T (4), 4));
         R (13 * I + 7) := To8 (Shift_Right (T (4), 4));
         R (13 * I + 8) := To8 (Shift_Right (T (4), 12) or Shift_Left (T (5), 1));
         R (13 * I + 9) := To8 (Shift_Right (T (5), 7) or Shift_Left (T (6), 6));
         R (13 * I + 10) := To8 (Shift_Right (T (6), 2));
         R (13 * I + 11) := To8 (Shift_Right (T (6), 10) or Shift_Left (T (7), 3));
         R (13 * I + 12) := To8 (Shift_Right (T (7), 5));
      end loop;
   end Polyt0_Pack;

   procedure Polyt0_Unpack (R : out Poly; A : Buf_T0) is
   begin
      R := (others => 0);
      for I in 0 .. 31 loop
         R (8 * I)     := Integer_32 ((Unsigned_32 (A (13 * I))
                                        or Shift_Left (Unsigned_32 (A (13 * I + 1)), 8)) and 16#1FFF#);
         R (8 * I + 1) := Integer_32 ((Shift_Right (Unsigned_32 (A (13 * I + 1)), 5)
                                        or Shift_Left (Unsigned_32 (A (13 * I + 2)), 3)
                                        or Shift_Left (Unsigned_32 (A (13 * I + 3)), 11)) and 16#1FFF#);
         R (8 * I + 2) := Integer_32 ((Shift_Right (Unsigned_32 (A (13 * I + 3)), 2)
                                        or Shift_Left (Unsigned_32 (A (13 * I + 4)), 6)) and 16#1FFF#);
         R (8 * I + 3) := Integer_32 ((Shift_Right (Unsigned_32 (A (13 * I + 4)), 7)
                                        or Shift_Left (Unsigned_32 (A (13 * I + 5)), 1)
                                        or Shift_Left (Unsigned_32 (A (13 * I + 6)), 9)) and 16#1FFF#);
         R (8 * I + 4) := Integer_32 ((Shift_Right (Unsigned_32 (A (13 * I + 6)), 4)
                                        or Shift_Left (Unsigned_32 (A (13 * I + 7)), 4)
                                        or Shift_Left (Unsigned_32 (A (13 * I + 8)), 12)) and 16#1FFF#);
         R (8 * I + 5) := Integer_32 ((Shift_Right (Unsigned_32 (A (13 * I + 8)), 1)
                                        or Shift_Left (Unsigned_32 (A (13 * I + 9)), 7)) and 16#1FFF#);
         R (8 * I + 6) := Integer_32 ((Shift_Right (Unsigned_32 (A (13 * I + 9)), 6)
                                        or Shift_Left (Unsigned_32 (A (13 * I + 10)), 2)
                                        or Shift_Left (Unsigned_32 (A (13 * I + 11)), 10)) and 16#1FFF#);
         R (8 * I + 7) := Integer_32 ((Shift_Right (Unsigned_32 (A (13 * I + 11)), 3)
                                        or Shift_Left (Unsigned_32 (A (13 * I + 12)), 5)) and 16#1FFF#);
         for J in 0 .. 7 loop
            R (8 * I + J) := Integer_32 (2**12) - R (8 * I + J);
         end loop;
      end loop;
   end Polyt0_Unpack;

   procedure Polyz_Pack (R : out Buf_Z; A : Poly) is
      T0, T1 : Unsigned_32;
   begin
      R := (others => 0);
      for I in 0 .. 127 loop
         T0 := Unsigned_32 (GAMMA1 - A (2 * I));
         T1 := Unsigned_32 (GAMMA1 - A (2 * I + 1));
         R (5 * I)     := To8 (T0);
         R (5 * I + 1) := To8 (Shift_Right (T0, 8));
         R (5 * I + 2) := To8 (Shift_Right (T0, 16) or Shift_Left (T1, 4));
         R (5 * I + 3) := To8 (Shift_Right (T1, 4));
         R (5 * I + 4) := To8 (Shift_Right (T1, 12));
      end loop;
   end Polyz_Pack;

   procedure Polyz_Unpack (R : out Poly; A : Buf_Z) is
   begin
      R := (others => 0);
      for I in 0 .. 127 loop
         R (2 * I)     := Integer_32 ((Unsigned_32 (A (5 * I))
                                        or Shift_Left (Unsigned_32 (A (5 * I + 1)), 8)
                                        or Shift_Left (Unsigned_32 (A (5 * I + 2)), 16)) and 16#FFFFF#);
         R (2 * I + 1) := Integer_32 ((Shift_Right (Unsigned_32 (A (5 * I + 2)), 4)
                                        or Shift_Left (Unsigned_32 (A (5 * I + 3)), 4)
                                        or Shift_Left (Unsigned_32 (A (5 * I + 4)), 12)));
         R (2 * I)     := GAMMA1 - R (2 * I);
         R (2 * I + 1) := GAMMA1 - R (2 * I + 1);
      end loop;
   end Polyz_Unpack;

   procedure Polyw1_Pack (R : out Buf_W1; A : Poly) is
   begin
      for I in 0 .. 127 loop
         R (I) := To8 (Unsigned_32 (A (2 * I)) or Shift_Left (Unsigned_32 (A (2 * I + 1)), 4));
      end loop;
   end Polyw1_Pack;

end Schild_Mldsa_Pack;
