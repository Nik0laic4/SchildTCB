# ML-KEM-768 NIST Known-Answer Test

Byte-for-byte conformance check of `Schild_Mlkem_Kem` (FIPS 203 / Kyber-768)
against the official NIST KAT vectors.

## Files

- `kat_run.adb` — Ada driver: reads `d || z || m` (96 bytes, hex) on stdin,
  runs `Kem_Keypair(d‖z)` and `Kem_Encaps(pk, m)`, prints `pk ‖ sk ‖ ct ‖ ss`
  as hex.
- `kat_check.py` — Python harness: implements the NIST AES-256 CTR_DRBG
  (`randombytes`), expands each 48-byte seed into `d‖z` and `m`, drives
  `kat_run`, and compares `pk/sk/ct/ss` against the `.rsp`.
- `PQCkemKAT_2400.rsp` — official ML-KEM-768 vectors (100 tuples), from
  <https://github.com/IBM/mlca/tree/main/KAT/ML-KEM-768>.

## Run

```sh
# from src/schild_core/ (GNAT toolchain on PATH)
GNAT=$(ls -1d ~/.local/share/alire/toolchains/gnat_native_*/bin | head -1)
export PATH="$GNAT:$PATH"
gnatmake -gnat2022 -I"$PWD/src/03_crypto" -D "$PWD/obj" \
    tests/mlkem_kat/kat_run.adb -o obj/kat_run
python3 tests/mlkem_kat/kat_check.py            # all 100 vectors
python3 tests/mlkem_kat/kat_check.py 3          # first 3 only
```

`kat_check.py` requires the `cryptography` Python package (for the AES-256
CTR_DRBG used by the NIST KAT format).

A passing run prints `count=N: pk=True sk=True ct=True ss=True` for all 100
vectors. Any `False` means a divergence from the standard.
