-- Copyright (C) 2026 Aleksandr Irganov
-- SPDX-License-Identifier: GPL-2.0-only
--
-- Schild TCB — Keccak-f[1600] permutation (FIPS 202, section 3).
--
-- Core primitive for SHAKE128/256 (used by ML-KEM / ML-DSA). Proved at
-- SPARK Level 4 (no runtime error): the 24-round loop with modular 5x5 lane
-- indexing, 64-bit rotations and modular additions.  Algorithmic conformance
-- is validated by the SHA3/SHAKE known-answer tests (FIPS 202), kept on the
-- sponge layer (Schild_Shake), not here.

with Interfaces; use Interfaces;

package Schild_Keccak_1600
  with SPARK_Mode => On
is
   subtype U64 is Unsigned_64;

   --  Lane index in the 5x5 state matrix (modular so index arithmetic wraps).
   type Lane_Index is mod 5;

   --  5x5 matrix of 64-bit lanes = 1600-bit state.
   type State_Type is array (Lane_Index, Lane_Index) of U64;

   --  One Keccak-f[1600] permutation (24 rounds, FIPS 202 §3.2).
   procedure Permute (State : in out State_Type);

end Schild_Keccak_1600;
