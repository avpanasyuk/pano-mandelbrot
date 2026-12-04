"""Lines for tb_m2_hstage: n random columns of three 14-bit sums and the 1920 output pixels.
usage: gen_hstage.py <dir> (hs.txt: count; per line: header, 768 groups of 168 bits, 1920 pixels of 36 bits)"""
import os
import sys
sys.path.insert(0, os.path.join(os.path.dirname(os.path.abspath(__file__)), '..', '..', 'scripts'))
import numpy as np
from m2_fixed import weights

rng = np.random.default_rng(5)
cases = [(1.0, 0.0, 1920), (2 ** .5, 0.3, 2720), (1.54, 1.5, 2961), (1.1, 3.9, 2200), (1.0, 800.5, 2961), (1.3, 100.25, 2400)]
with open(os.path.join(sys.argv[1], 'hs.txt'), 'w', newline='\n') as f:
    f.write('%d\n' % len(cases))
    for s, c0, n in cases:
        si, e0, width = int(round(s * (1 << 24))), int(round(c0 * (1 << 24))), int(round(s * 256))
        rec = int(round((1 << 14) / (width / 256) ** 2))
        e = np.clip((e0 + si * np.arange(1921, dtype=np.int64)) >> 16, 0, n << 8)
        idx, w = weights(e, n, 8, width)
        col = rng.integers(0, 16384, (3072, 3))
        tot = (col[idx] * w[:, :, None]).sum(1)
        lin = np.minimum(((tot >> 6) * rec + (1 << 16)) >> 17, 4095)
        f.write('%x %x %x %x %x\n' % (e0, si, width, n, rec))
        for b in range(768):
            f.write('%042x\n' % sum(int(col[4 * b + g, c]) << (42 * g + 14 * c) for g in range(4) for c in range(3)))
        for p in lin:
            f.write('%09x\n' % sum(int(p[c]) << (12 * c) for c in range(3)))
print(len(cases), 'lines')
