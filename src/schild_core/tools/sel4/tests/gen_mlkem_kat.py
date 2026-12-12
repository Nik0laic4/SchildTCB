#!/usr/bin/env python3
# Генерирует tools/sel4/tests/mlkem_kat.adb (чистый Ada, самодостаточный)
# с hardcoded NIST-векторами + KEM roundtrip.  Запускать из src/schild_core/.
import subprocess, textwrap

from cryptography.hazmat.primitives.ciphers import Cipher, algorithms, modes

class DRBG:
    def __init__(s): s.Key=bytes(32); s.V=bytes(16)
    def ecb(s,b):
        c=Cipher(algorithms.AES(s.Key),modes.ECB()); e=c.encryptor(); return e.update(b)+e.finalize()
    def upd(s,p):
        t=b''
        for _ in range(3):
            s.V=((int.from_bytes(s.V,'big')+1)%(1<<128)).to_bytes(16,'big'); t+=s.ecb(s.V)
        if p is not None: t=bytes(a^b for a,b in zip(t,p))
        s.Key=t[:32]; s.V=t[32:48]
    def init(s,x): s.Key=bytes(32); s.V=bytes(16); s.upd(bytearray(x))
    def gen(s,n):
        o=b''
        while len(o)<n:
            s.V=((int.from_bytes(s.V,'big')+1)%(1<<128)).to_bytes(16,'big'); o+=s.ecb(s.V)
        s.upd(None); return o[:n]

seeds = [
    '061550234D158C5EC95595FE04EF7A25767F2E24CC2BC479D09D86DC9ABCFDE7056A8C266F9EF97ED08541DBD2E1FFA1',
    '0716AE55AE6663DBC1F04B9C743B2E6FD7CCDEA0C31B37090B1F0CB7847AF835B0B1C32DAE2B05BD78E75E43AF5B8077',
]

vecs = []
for seed in seeds:
    d = DRBG(); d.init(bytes.fromhex(seed)); dz = d.gen(64); m = d.gen(32)
    r = subprocess.run(['./obj/kat_run'], input=(dz+m).hex().upper().encode(), capture_output=True)
    out = r.stdout.decode().strip()
    pk = out[:2368]; sk = out[2368:2368+4800]; ct = out[2368+4800:2368+4800+2176]; ss = out[2368+4800+2176:]
    vecs.append((dz[:32].hex().upper(), dz[32:].hex().upper(), m.hex().upper(), pk, sk, ct, ss))

def emit_str(name, h):
    lines = textwrap.wrap(h, 64)
    out = f'   {name} : constant String :=\n'
    for i, ln in enumerate(lines):
        sep = ' &' if i < len(lines)-1 else ';'
        out += f'     "{ln}"{sep}\n'
    return out

L = []
L.append('-- Copyright (C) 2026 Aleksandr Irganov')
L.append('-- SPDX-License-Identifier: GPL-2.0-only')
L.append('--')
L.append('-- ML-KEM-768 known-answer test (FIPS 203).  Host-side, pure Ada.')
L.append('--   * NIST KAT vectors 0 and 1 (PQCkemKAT_2400.rsp), byte-for-byte')
L.append('--     via Kem_Keypair/Kem_Encaps (d/z/m expanded offline from the seed).')
L.append('--   * KeyGen -> Encaps -> Decaps round-trip (shared secret recovered).')
L.append('-- Exits with a non-zero status if any check fails.')
L.append('--')
L.append('-- The full 100-vector NIST KAT (with the AES-256 CTR_DRBG) lives in')
L.append('-- tests/mlkem_kat/ (kat_check.py + PQCkemKAT_2400.rsp).  This pure-Ada')
L.append('-- program is a no-Python regression subset.')
L.append('')
L.append('with Ada.Command_Line;')
L.append('with Ada.Text_IO;')
L.append('with Interfaces;          use Interfaces;')
L.append('with Schild_Mlkem_Kem;    use Schild_Mlkem_Kem;')
L.append('with Schild_Mlkem_Indcpa; use Schild_Mlkem_Indcpa;')
L.append('with Schild_Mlkem_Sym;    use Schild_Mlkem_Sym;')
L.append('with Schild_Shake;        use Schild_Shake;')
L.append('')
L.append('procedure Mlkem_KAT is')
L.append('   Failures : Natural := 0;')
L.append('')
L.append('   function Hex_Val (C : Character) return Unsigned_8 is')
L.append('   begin')
L.append("      if C in '0' .. '9' then return Unsigned_8 (Character'Pos (C) - 48);")
L.append("      else return Unsigned_8 (Character'Pos (C) - Character'Pos ('A') + 10);")
L.append('      end if;')
L.append('   end Hex_Val;')
L.append('')
L.append('   procedure Decode32 (S : String; B : out Seed_32) is')
L.append('   begin')
L.append('      for I in 0 .. 31 loop')
L.append('         B (I) := Shift_Left (Hex_Val (S (2*I+1)), 4) or Hex_Val (S (2*I+2));')
L.append('      end loop;')
L.append('   end Decode32;')
L.append('')
L.append('   procedure Decode1184 (S : String; B : out Buf_1184) is')
L.append('   begin')
L.append('      for I in 0 .. 1183 loop')
L.append('         B (I) := Shift_Left (Hex_Val (S (2*I+1)), 4) or Hex_Val (S (2*I+2));')
L.append('      end loop;')
L.append('   end Decode1184;')
L.append('')
L.append('   procedure Decode1088 (S : String; B : out Buf_1088) is')
L.append('   begin')
L.append('      for I in 0 .. 1087 loop')
L.append('         B (I) := Shift_Left (Hex_Val (S (2*I+1)), 4) or Hex_Val (S (2*I+2));')
L.append('      end loop;')
L.append('   end Decode1088;')
L.append('')
L.append('   procedure Decode2400 (S : String; B : out Buf_2400) is')
L.append('   begin')
L.append('      for I in 0 .. 2399 loop')
L.append('         B (I) := Shift_Left (Hex_Val (S (2*I+1)), 4) or Hex_Val (S (2*I+2));')
L.append('      end loop;')
L.append('   end Decode2400;')
L.append('')
L.append('   procedure Check (Cond : Boolean; Name : String) is')
L.append('   begin')
L.append('      if not Cond then')
L.append('         Ada.Text_IO.Put_Line ("FAIL: " & Name);')
L.append('         Failures := Failures + 1;')
L.append('      end if;')
L.append('   end Check;')
L.append('')
L.append('   procedure Roundtrip is')
L.append('      Coins : Buf_64 := (others => 0);')
L.append('      Pk : Buf_1184; Sk : Buf_2400; Ct : Buf_1088; Ss1, Ss2 : Seed_32;')
L.append('   begin')
L.append('      Kem_Keypair (Pk, Sk, Coins);')
L.append('      Kem_Encaps (Ct, Ss1, Pk, Coins (0 .. 31));')
L.append('      Kem_Decaps (Ss2, Ct, Sk);')
L.append('      Check (Ss1 = Ss2, "roundtrip ss");')
L.append('   end Roundtrip;')
L.append('')
L.append('   procedure Nist_Vector (')
L.append('     D, Z, M : String;')
L.append('     Pk_Exp, Sk_Exp, Ct_Exp, Ss_Exp : String) is')
L.append('      Dv, Zv, Mv : Seed_32;')
L.append('      Coins : Buf_64;')
L.append('      Pk : Buf_1184; Sk : Buf_2400; Ct : Buf_1088; Ss : Seed_32;')
L.append('      PkE : Buf_1184; SkE : Buf_2400; CtE : Buf_1088; SsE : Seed_32;')
L.append('   begin')
L.append('      Decode32 (D, Dv); Decode32 (Z, Zv); Decode32 (M, Mv);')
L.append('      Coins (0 .. 31) := Dv; Coins (32 .. 63) := Zv;')
L.append('      Kem_Keypair (Pk, Sk, Coins);')
L.append('      Kem_Encaps (Ct, Ss, Pk, Mv);')
L.append('      Decode1184 (Pk_Exp, PkE); Decode2400 (Sk_Exp, SkE);')
L.append('      Decode1088 (Ct_Exp, CtE); Decode32 (Ss_Exp, SsE);')
L.append('      Check (Pk = PkE, "pk");')
L.append('      Check (Sk = SkE, "sk");')
L.append('      Check (Ct = CtE, "ct");')
L.append('      Check (Ss = SsE, "ss");')
L.append('   end Nist_Vector;')
L.append('')
L.append('begin')
# String constants must be declared before `begin`, so emit them now and
# collect the call statements separately.
decls = []
calls = []
for idx, (D, Z, M, pk, sk, ct, ss) in enumerate(vecs):
    decls.append(f'   --  NIST KAT count = {idx}')
    decls.append(emit_str(f'D{idx}', D))
    decls.append(emit_str(f'Z{idx}', Z))
    decls.append(emit_str(f'M{idx}', M))
    decls.append(emit_str(f'Pk{idx}', pk))
    decls.append(emit_str(f'Sk{idx}', sk))
    decls.append(emit_str(f'Ct{idx}', ct))
    decls.append(emit_str(f'Ss{idx}', ss))
    calls.append(f'   Nist_Vector (D{idx}, Z{idx}, M{idx}, Pk{idx}, Sk{idx}, Ct{idx}, Ss{idx});')

# Insert declarations BEFORE the `begin` (i.e. remove the trailing 'begin' we
# just appended, add declarations, then re-add begin).
L.pop()  # remove 'begin'
L.extend(decls)
L.append('')
L.append('begin')
L.append('   Roundtrip;')
L.append('')
L.extend(calls)
L.append('')
L.append('   if Failures = 0 then')
L.append('      Ada.Text_IO.Put_Line ("ML-KEM KAT: OK");')
L.append('   else')
L.append("      Ada.Text_IO.Put_Line (\"ML-KEM KAT: \" & Natural'Image (Failures) & \" failure(s)\");")
L.append('      Ada.Command_Line.Set_Exit_Status (Ada.Command_Line.Failure);')
L.append('   end if;')
L.append('end Mlkem_KAT;')

with open('tools/sel4/tests/mlkem_kat.adb', 'w') as f:
    f.write('\n'.join(L) + '\n')
print(f'generated mlkem_kat.adb: {len(vecs)} vectors, {len("\n".join(L))} lines, {sum(len(x) for x in "\n".join(L))} chars')
