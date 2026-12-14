"""Expected pixels for tb_m2_view: LINES display lines of frame record 31 from a keyframe whose counts are a function of
(row, column), through the palette, the direct two-dimensional sums and the sRGB table. usage: gen_view.py <dir> [<width> <height>]"""
import os
import sys
sys.path.insert(0, os.path.join(os.path.dirname(os.path.abspath(__file__)), '..', '..', 'scripts'))
import numpy as np
import m2_pal
import m2_tables as t
from m2_fixed import weights

LINES = 20
PIX, HEIGHT = (int(v) for v in sys.argv[2:4]) if len(sys.argv) > 2 else (t.PIX, t.LINES)
ex0, ey0, si, width, *recs = t.record(1.53, PIX, HEIGHT)
ex = (ex0 + si * np.arange(PIX + 1, dtype=np.int64)) >> 16
ey = (ey0 + si * np.arange(LINES + 1, dtype=np.int64)) >> 16
rows = int(ey[-1] >> 8) + 2
r, c = np.mgrid[0:rows, 0:t.NX]
cnt = (r * 37 + c * 11 + (r * c >> 5)) & 0x3fff
cnt[(r & 31) == 5] = 0xffff
key = m2_pal.rgb(cnt)
ix, wx = weights(ex, t.NX, 8, width)
base, sr = si >> 16, t.srgb()
with open(os.path.join(sys.argv[1], 'view.txt'), 'w', newline='\n') as f:
    for k in range(LINES):
        h = int(ey[k + 1] - ey[k])
        v = np.zeros((t.NX, 3), np.int64)
        for q in range(int(ey[k] >> 8), int((ey[k + 1] - 1) >> 8) + 1):
            v += key[q] * (min(int(ey[k + 1]), (q + 1) << 8) - max(int(ey[k]), q << 8))
        v >>= 7
        tot = (v[ix] * wx[:, :, None]).sum(1)
        lin = np.minimum(((tot >> 6) * recs[h - base] + (1 << 16)) >> 17, 4095)
        for p in sr[lin]:
            f.write('%02x%02x%02x\n' % (p[2], p[1], p[0]))
