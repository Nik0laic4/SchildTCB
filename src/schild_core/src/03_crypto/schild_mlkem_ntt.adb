-- Copyright (C) 2026 Aleksandr Irganov
-- SPDX-License-Identifier: GPL-2.0-only
--
-- NTT loop bodies: trusted seam (SPARK_Mode Off) — the nested-butterfly
-- coefficient bounds are beyond the SMT provers.  Validated by the ML-KEM
-- known-answer tests (Poly_Mul matches schoolbook); the modular reductions are
-- proved in Schild_Mlkem_Ntt_Reduce.

pragma SPARK_Mode (Off);

with Interfaces; use Interfaces;

package body Schild_Mlkem_Ntt is

   --  Twiddle factors (FIPS 203 / Kyber), 128 values indexed 0..127.
   Zetas : constant array (0 .. 127) of Coeff :=
     (-1044,  -758,  -359, -1517,  1493,  1422,   287,   202,
       -171,   622,  1577,   182,   962, -1202, -1474,  1468,
        573, -1325,   264,   383,  -829,  1458, -1602,  -130,
       -681,  1017,   732,   608, -1542,   411,  -205, -1571,
       1223,   652,  -552,  1015, -1293,  1491,  -282, -1544,
        516,    -8,  -320,  -666, -1618, -1162,   126,  1469,
       -853,   -90,  -271,   830,   107, -1421,  -247,  -951,
       -398,   961, -1508,  -725,   448, -1065,   677, -1275,
      -1103,   430,   555,   843, -1251,   871,  1550,   105,
        422,   587,   177,  -235,  -291,  -460,  1574,  1653,
       -246,   778,  1159,  -147,  -777,  1483,  -602,  1119,
      -1590,   644,  -872,   349,   418,   329,  -156,   -75,
        817,  1097,   603,   610,  1322, -1285, -1465,   384,
      -1215,  -136,  1218, -1335,  -874,   220, -1187, -1659,
      -1185, -1530, -1278,   794, -1510,  -854,  -870,   478,
       -108,  -308,   996,   991,   958, -1460,  1522,  1628);

   Lens_Fwd : constant array (0 .. 6) of Natural := (128, 64, 32, 16, 8, 4, 2);
   Lens_Inv : constant array (0 .. 6) of Natural := (2, 4, 8, 16, 32, 64, 128);

   procedure Ntt (P : in out Poly) is
      K : Natural := 1;
   begin
      for Layer in 0 .. 6 loop
         declare
            Len     : constant Natural := Lens_Fwd (Layer);
            NGroups : constant Natural := 256 / (2 * Len);
         begin
            for G in 0 .. NGroups - 1 loop
               declare
                  Start : constant Natural := G * 2 * Len;
                  Zeta  : constant Coeff   := Zetas (K);
               begin
                  K := K + 1;
                  for J in Start .. Start + Len - 1 loop
                     declare
                        T : constant Coeff := Fqmul (Zeta, P (J + Len));
                     begin
                        P (J + Len) := P (J) - T;
                        P (J)       := P (J) + T;
                     end;
                  end loop;
               end;
            end loop;
         end;
      end loop;
   end Ntt;

   procedure Invntt (P : in out Poly) is
      K : Natural := 127;
   begin
      for Layer in 0 .. 6 loop
         declare
            Len     : constant Natural := Lens_Inv (Layer);
            NGroups : constant Natural := 256 / (2 * Len);
         begin
            for G in 0 .. NGroups - 1 loop
               declare
                  Start : constant Natural := G * 2 * Len;
                  Zeta  : constant Coeff   := Zetas (K);
               begin
                  K := K - 1;
                  for J in Start .. Start + Len - 1 loop
                     declare
                        T : constant Coeff := P (J);
                     begin
                        P (J)       := Barrett_Reduce (T + P (J + Len));
                        P (J + Len) := Fqmul (Zeta, P (J + Len) - T);
                     end;
                  end loop;
               end;
            end loop;
         end;
      end loop;

      for J in 0 .. 255 loop
         P (J) := Fqmul (P (J), 1441);
      end loop;
   end Invntt;

   procedure Basemul
     (R0, R1 : out Coeff;
      A0, A1 : Coeff;
      B0, B1 : Coeff;
      Zeta   : Coeff)
   is
   begin
      R0 := Fqmul (A1, B1);
      R0 := Fqmul (R0, Zeta);
      R0 := R0 + Fqmul (A0, B0);
      R1 := Fqmul (A0, B1);
      R1 := R1 + Fqmul (A1, B0);
   end Basemul;

   procedure Poly_Ntt (P : in out Poly) is
   begin
      Ntt (P);
      for J in 0 .. 255 loop
         P (J) := Barrett_Reduce (P (J));
      end loop;
   end Poly_Ntt;

   procedure Poly_Invntt_Tomont (P : in out Poly) is
   begin
      Invntt (P);
   end Poly_Invntt_Tomont;

   procedure Poly_Mul (R : out Poly; A, B : Poly) is
      TA : Poly := A;
      TB : Poly := B;
   begin
      R := (others => 0);
      Poly_Ntt (TA);
      Poly_Ntt (TB);
      for I in 0 .. 63 loop
         Basemul (R (4 * I),     R (4 * I + 1),
                  TA (4 * I),     TA (4 * I + 1),
                  TB (4 * I),     TB (4 * I + 1),
                  Zetas (64 + I));
         Basemul (R (4 * I + 2), R (4 * I + 3),
                  TA (4 * I + 2), TA (4 * I + 3),
                  TB (4 * I + 2), TB (4 * I + 3),
                  -Zetas (64 + I));
      end loop;
      Poly_Invntt_Tomont (R);
   end Poly_Mul;

   procedure Poly_Basemul (R : out Poly; A, B : Poly) is
   begin
      R := (others => 0);
      for I in 0 .. 63 loop
         Basemul (R (4 * I),     R (4 * I + 1),
                  A (4 * I),     A (4 * I + 1),
                  B (4 * I),     B (4 * I + 1),
                  Zetas (64 + I));
         Basemul (R (4 * I + 2), R (4 * I + 3),
                  A (4 * I + 2), A (4 * I + 3),
                  B (4 * I + 2), B (4 * I + 3),
                  -Zetas (64 + I));
      end loop;
   end Poly_Basemul;

end Schild_Mlkem_Ntt;
