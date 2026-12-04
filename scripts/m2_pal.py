"""Palette table for rtl/m2/m2_palette.v: 1024 phases of m2_model.colour, 12-bit linear {c2, c1, c0}; and, with a second
argument, test vectors (count, colour) for tb_m2_palette. usage: m2_pal.py <pal.hex> [<vec.txt>]"""
import sys
import numpy as np
import m2_model as m

tab = np.rint(m.colour((np.arange(1024) + 0.5) / 1024 * 48) * 4095).astype(int)      # entry centre


def rgb(c):
    """Integer model: 16-bit 12.4 counts -> 12-bit linear RGB; 0xFFFF (inside) is black."""
    out = tab[(c * 1365 >> 10) & 1023]
    return np.where((c == 0xFFFF)[..., None], 0, out)


if __name__ == '__main__':
    with open(sys.argv[1], 'w', newline='\n') as f:
        for t in tab:
            f.write('%09x\n' % (t[0] | t[1] << 12 | t[2] << 24))
    c = np.arange(65535)
    e = rgb(c) / 4095 - m.colour((c * 1365 / 1024) / 1024 * 48)
    print('table step against the continuous curve, 12-bit levels: rms %.1f max %.1f; in 8-bit sRGB max %d'
          % (np.sqrt((e * e).mean()) * 4095, abs(e).max() * 4095, abs(m.to8(rgb(c) / 4095).astype(int) - m.to8(m.colour((c * 1365 / 1024) / 1024 * 48)).astype(int)).max()))
    if len(sys.argv) > 2:
        rng = np.random.default_rng(7)
        v = np.concatenate([rng.integers(0, 65536, (2000, 4)), np.array([[0, 1, 65535, 65534], [65535] * 4, [767, 768, 769, 65535]])])
        with open(sys.argv[2], 'w', newline='\n') as f:
            f.write('%d\n' % len(v))
            for r in v:
                o = rgb(r)
                f.write('%016x %036x\n' % (sum(int(r[g]) << (16 * g) for g in range(4)), sum(int(o[g, k]) << (36 * g + 12 * k) for g in range(4) for k in range(3))))
