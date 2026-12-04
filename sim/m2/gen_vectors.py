"""Vectors for tb_m2_filter from the integer model (scripts/m2_fixed.py weights): random and edge-clamped footprints,
random vertical sums including all-ones. First line: the case count; per case a header line and 1920 result lines. usage: gen_vectors.py <vec.txt>"""
import os
import sys
sys.path.insert(0, os.path.join(os.path.dirname(os.path.abspath(__file__)), '..', '..', 'scripts'))
import numpy as np
from m2_fixed import weights

rng = np.random.default_rng(1)
N = 1920
cases = [(1.0, 0.0, 1920), (2 ** .5, 0.0, 2716), (1.2, -3.7, 2300), (1.3, 5.25, 2400), (2 ** .5, 200.3, 2961), (1.0, 0.999, 1900), (1.54, 1.5, 2961)]
cases += [(rng.uniform(1, 2 ** .5), rng.uniform(-4, 300), int(rng.integers(1900, 2961))) for _ in range(6)]
clamped = 0
with open(sys.argv[1], 'w', newline='\n') as out:
    out.write('%d\n' % len(cases))
    for ci, (s, c0, n) in enumerate(cases):
        si, e0 = int(round(s * (1 << 24))), int(round(c0 * (1 << 24)))
        width = int(round(s * 256))
        rec = int(round((1 << 14) / (width / 256) ** 2))
        e = np.clip((e0 + si * np.arange(N + 1, dtype=np.int64)) >> 16, 0, n << 8)
        idx, w = weights(e, n, 8, width)
        w = np.pad(w, ((0, 0), (0, max(0, 3 - w.shape[1]))))
        assert not w[:, 3:].any()
        w = w[:, :3]
        assert (w.sum(1) <= 512).all()
        clamped += int((w.sum(1) < width).sum())
        v = rng.integers(0, 16384, (N, 3))
        v[::7] = 16383
        if ci == 0:
            v[:] = 4095 * 256 >> 7                       # white at s = 1
        lin = np.minimum((((v * w).sum(1) >> 6) * rec + (1 << 16)) >> 17, 4095)
        i0 = e[:-1] >> 8
        out.write('%x %x %x %x %x\n' % (e0 & (2 ** 39 - 1), si, width, n, rec))
        for k in range(N):
            out.write('%x %x %x %x %x %x %x %x\n' % (i0[k], *w[k], *v[k], lin[k]))
        if ci == 0:
            print('white at s = 1 ->', set(lin.tolist()))
print(len(cases), 'cases,', clamped, 'clamped footprints')
