"""Frames for tb_m2_resample: random keyframe samples and the expected pixels, from the direct two-dimensional sums.
usage: gen_resample.py <dir> (rs.txt: frame count; per frame the header, the rows' beats, LINES*PIX pixels)"""
import os
import sys
sys.path.insert(0, os.path.join(os.path.dirname(os.path.abspath(__file__)), '..', '..', 'scripts'))
import numpy as np
from m2_fixed import weights

LINES, PIX = 24, 192
rng = np.random.default_rng(6)
cases = [(1.0, 0.25, 0.5), (2 ** .5, 2.3, 1.9), (1.2363, 3.7, 0.1), (1.54, 1.5, 2.75), (1.0001, 0.6, 3.999)]
wides = 0
with open(os.path.join(sys.argv[1], 'rs.txt'), 'w', newline='\n') as f:
    f.write('%d\n' % len(cases))
    for s, cx, cy in cases:
        si, ex0, ey0, width = int(s * (1 << 24)), int(round(cx * (1 << 24))), int(round(cy * (1 << 24))), int(round(s * 256))
        n, rows = int(cx + s * PIX) + 4, int(cy + s * LINES) + 4
        ng = -(-n // 4)
        key = rng.integers(0, 4096, (rows, 4 * ng, 3))
        key[::4] = 4095
        ex = (ex0 + si * np.arange(PIX + 1, dtype=np.int64)) >> 16
        ey = (ey0 + si * np.arange(LINES + 1, dtype=np.int64)) >> 16
        assert ex[-1] <= n << 8 and ey[-1] <= rows << 8
        ix, wx = weights(ex, n, 8, width)
        base = si >> 16
        recs = [int(round(2 ** 30 / (width * h))) for h in (base, base + 1)]
        f.write('%x %x %x %x %x %x %x %x %x\n' % (ex0, ey0, si, width, n, rows, ng, *recs))
        for r in range(rows):
            for b in range(ng):
                f.write('%036x\n' % sum(int(key[r, 4 * b + g, c]) << (36 * g + 12 * c) for g in range(4) for c in range(3)))
        for k in range(LINES):
            h = int(ey[k + 1] - ey[k])
            assert h in (base, base + 1)
            wides += h != base
            v = np.zeros((4 * ng, 3), np.int64)
            for r in range(int(ey[k] >> 8), int((ey[k + 1] - 1) >> 8) + 1):
                v += key[r] * (min(int(ey[k + 1]), (r + 1) << 8) - max(int(ey[k]), r << 8))
            v >>= 7
            tot = (v[ix] * wx[:, :, None]).sum(1)
            lin = np.minimum(((tot >> 6) * recs[h - base] + (1 << 16)) >> 17, 4095)
            for p in lin:
                f.write('%09x\n' % sum(int(p[c]) << (12 * c) for c in range(3)))
assert wides > 10
print(len(cases), 'frames,', wides, 'wide lines')
