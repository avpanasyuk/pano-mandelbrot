"""Rows and expected vertical sums for tb_m2_vstage. The expected sums are the direct per-line overlap sums, computed
without the carry trick. Writes rows.txt (w fresh last carry, then 8 beats of 144 bits) and sums.txt (168 bits per beat).
usage: gen_vstage.py <dir>"""
import os
import sys
import numpy as np

rng = np.random.default_rng(3)
d = sys.argv[1]
BEATS = 8
rows_f, sums_f = open(os.path.join(d, 'rows.txt'), 'w', newline='\n'), open(os.path.join(d, 'sums.txt'), 'w', newline='\n')
nrow = nline = 0
for s, c0 in ((1.0, 0.0), (1.0, 0.37), (1.0001, 3.2), (1.2, 4.9), (2 ** .5, 1.1), (1.54, 2.6)):
    DH = 60
    e = (int(round(c0 * (1 << 24))) + int(round(s * (1 << 24))) * np.arange(DH + 1, dtype=np.int64)) >> 16
    r0, r1 = int(e[0] >> 8), int((e[-1] - 1) >> 8)
    smp = rng.integers(0, 4096, (r1 + 1, BEATS, 4, 3))
    smp[r0::5] = 4095
    k, carried = 0, False
    for r in range(r0, r1 + 1):
        lo, hi = r << 8, (r + 1) << 8
        a = max(lo, int(e[k]))
        last = e[k + 1] <= hi
        carry = bool(e[k + 1] < hi)
        fresh = not carried and (e[k] >= lo)
        rows_f.write('%x %x %x %x\n' % (min(int(e[k + 1]), hi) - a, int(fresh), int(last), int(carry)))
        nrow += 1
        for b in range(BEATS):
            rows_f.write('%036x\n' % sum(int(smp[r, b, g, c]) << (36 * g + 12 * c) for g in range(4) for c in range(3)))
        carried = carry
        if last:
            tot = np.zeros((BEATS, 4, 3), np.int64)
            for q in range(int(e[k] >> 8), int((e[k + 1] - 1) >> 8) + 1):
                tot += smp[q] * (min(int(e[k + 1]), (q + 1) << 8) - max(int(e[k]), q << 8))
            for b in range(BEATS):
                sums_f.write('%042x\n' % sum((int(tot[b, g, c]) >> 7) << (42 * g + 14 * c) for g in range(4) for c in range(3)))
            nline += 1
            k += 1
        if k == DH:
            break
rows_f.close(); sums_f.close()
open(os.path.join(d, 'count.txt'), 'w').write('%d %d\n' % (nrow, nline))
print(nrow, 'rows,', nline, 'lines')
