import subprocess, sys
from cryptography.hazmat.primitives.ciphers import Cipher, algorithms, modes

class AES256_CTR_DRBG:
    def __init__(self):
        self.Key = bytes(32)
        self.V = bytes(16)

    def ecb(self, block):
        c = Cipher(algorithms.AES(self.Key), modes.ECB())
        e = c.encryptor()
        return e.update(block) + e.finalize()

    def update(self, provided):
        temp = b''
        for _ in range(3):
            self.V = ((int.from_bytes(self.V, 'big') + 1) % (1 << 128)).to_bytes(16, 'big')
            temp += self.ecb(self.V)
        if provided is not None:
            temp = bytes(a ^ b for a, b in zip(temp, provided))
        self.Key = temp[:32]
        self.V = temp[32:48]

    def init(self, seed):
        self.Key = bytes(32)
        self.V = bytes(16)
        self.update(bytearray(seed))

    def gen(self, n):
        out = b''
        while len(out) < n:
            self.V = ((int.from_bytes(self.V, 'big') + 1) % (1 << 128)).to_bytes(16, 'big')
            out += self.ecb(self.V)
        self.update(None)
        return out[:n]

def run_ada(coins96):
    r = subprocess.run(['./obj/kat_run'], input=coins96.hex().upper().encode(), capture_output=True)
    return r.stdout.decode().strip()

def parse_rsp():
    with open('tests/mlkem_kat/PQCkemKAT_2400.rsp') as f:
        data = f.read()
    blocks = data.strip().split('\n\n')
    vecs = []
    for b in blocks:
        d = {}
        for line in b.split('\n'):
            if ' = ' in line:
                k, v = line.split(' = ', 1)
                d[k.strip()] = v.strip()
        if 'count' in d and 'pk' in d:
            vecs.append(d)
    return vecs

def main():
    vecs = parse_rsp()
    n = int(sys.argv[1]) if len(sys.argv) > 1 else len(vecs)
    for vec in vecs[:n]:
        seed = bytes.fromhex(vec['seed'])
        # keypair: randombytes(64) -> d || z; enc: randombytes(32) -> m (NO re-seed)
        drbg = AES256_CTR_DRBG()
        drbg.init(seed)
        dz = drbg.gen(64)
        m = drbg.gen(32)
        coins96 = dz + m
        out = run_ada(coins96)
        pk = out[0:2368]
        sk = out[2368:2368+4800]
        ct = out[2368+4800:2368+4800+2176]
        ss = out[2368+4800+2176:]
        ok_pk = pk.upper() == vec['pk']
        ok_sk = sk.upper() == vec['sk']
        ok_ct = ct.upper() == vec['ct']
        ok_ss = ss.upper() == vec['ss']
        print(f"count={vec['count']}: pk={ok_pk} sk={ok_sk} ct={ok_ct} ss={ok_ss}")
        if not all([ok_pk, ok_sk, ok_ct, ok_ss]):
            print(f"  expected ss={vec['ss'][:32]}... got ss={ss[:32]}...")
            break

main()
