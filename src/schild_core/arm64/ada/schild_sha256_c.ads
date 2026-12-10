-- Copyright (C) 2026 Aleksandr Irganov
-- SPDX-License-Identifier: GPL-2.0-only

-- Thin C-visible wrapper around Schild_HMAC_SHA256.SHA256 (FIPS 180-4).
-- The SHA-256 core is KAT-validated (RFC 4231 / NIST); this package is
-- SPARK_Mode => Off because the Address -> Byte_Array slice and the C export
-- are trusted shims (same trust boundary as the other C-interop declarations).
-- Requirement: GENET-HLR-13 (folder-exchange Phase 3 — integrity).

with Schild_HMAC_SHA256; use Schild_HMAC_SHA256;
with Interfaces;         use Interfaces;
with System;

package Schild_Sha256_C with SPARK_Mode => Off is

   --  Compute SHA-256 (FIPS 180-4) of the `Len` bytes at `Data`, writing the
   --  32-byte digest (four big-endian Unsigned_64 words, h0||h1, h2||h3, …)
   --  to `Hash`.  `Hash` must point to a 32-byte buffer.
   procedure Schild_Sha256 (Data : System.Address; Len : Integer; Hash : System.Address)
     with Export, Convention => C, External_Name => "schild_sha256";

end Schild_Sha256_C;
