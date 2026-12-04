"""Fraction table for rtl/m2/m2_render.v: 16 (1 - log2(log2|z|)) against |z|^2 at the escape, in steps of 1/8 (entry centre), as
6-bit two's complement; the smooth count is 16 n + that. Entries below |z|^2 = 4 are never read. usage: m2_smooth.py <smooth.hex>"""
import sys
import numpy as np

m = (np.arange(512) + 0.5) / 8
tab = np.rint(16 * (1 - np.log2(np.log2(np.maximum(m, 4)) / 2))).astype(int)

if __name__ == '__main__':
    with open(sys.argv[1], 'w', newline='\n') as f:
        for t in tab:
            f.write('%02x\n' % (t & 63))
    print('smooth: entries %d to %d; largest step between neighbours %d' % (tab.min(), tab.max(), abs(np.diff(tab)).max()))
