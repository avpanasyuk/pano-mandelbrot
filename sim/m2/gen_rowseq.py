"""Expected row commands for tb_m2_rowseq, from the edges alone. usage: gen_rowseq.py <dir> (seq.txt: the case count, then per
case a header line and the commands, ended by a line 'ffff 0 0 0 0 0')"""
import os
import sys
import numpy as np

rng = np.random.default_rng(4)
cases = [(1.0, 0.0, 1080), (1.0, 0.37, 1081), (1.0001, 3.2, 1300), (2 ** .5, 1.1, 1665), (1.54, 2.6, 1665), (1.2, -2.5, 1290), (1.9999, 5.0, 2000)]
cases += [(rng.uniform(1, 1.55), rng.uniform(0, 80), 1700) for _ in range(5)]
tot = 0
with open(os.path.join(sys.argv[1], 'seq.txt'), 'w', newline='\n') as f:
    f.write('%d\n' % len(cases))
    for s, c0, n in cases:
        si, e0 = int(s * (1 << 24)), int(round(c0 * (1 << 24)))
        e = (e0 + si * np.arange(1081, dtype=np.int64)) >> 16
        f.write('%x %x %x\n' % (e0 & (2 ** 39 - 1), si, n))
        for r in range(int(e[0] >> 8), int((e[-1] - 1) >> 8) + 1):
            lo, hi = r * 256, r * 256 + 256
            k = int(np.searchsorted(e, lo, 'right')) - 1        # the line holding the row's first unit (or the frame's first)
            k = max(k, 0)
            # the row's command belongs to the line it ends in or is inside of: the first line with a part not yet carried
            parts = [(j, min(int(e[j + 1]), hi) - max(int(e[j]), lo)) for j in (k, k + 1) if j < 1080 and min(int(e[j + 1]), hi) > max(int(e[j]), lo)]
            j, w = parts[0]
            assert 1 <= w <= 256
            last, carry = int(e[j + 1] <= hi), int(e[j + 1] < hi)
            if carry and j + 1 < 1080:
                assert len(parts) == 2 and parts[0][1] + parts[1][1] == 256
            fresh = int(e[j] >= lo)
            assert int(e[j + 1] - e[j]) <= 512
            wide = int(int(e[j + 1] - e[j]) != si >> 16)
            f.write('%x %x %x %x %x %x\n' % (min(max(r, 0), n - 1), w, fresh, last, carry, wide))
            tot += 1
        f.write('ffff 0 0 0 0 0\n')
print(len(cases), 'cases', tot, 'commands')
