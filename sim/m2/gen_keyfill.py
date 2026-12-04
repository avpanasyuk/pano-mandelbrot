"""Expected samples for tb_m2_keyfill (key.txt) and, with 10 more fraction bits in the coordinates, tb_m2_render (keyr.txt), by
mandel_core's integer arithmetic; keyr.txt carries the smooth fraction. usage: gen_keyfill.py <dir>"""
import os
import sys
sys.path.insert(0, os.path.join(os.path.dirname(os.path.abspath(__file__)), '..', '..', 'scripts'))
import m2_smooth

NX, NY, MAXIT, ONE = 32, 10, 64, 1 << 31
X0, Y0, D = -3 * ONE // 2, -ONE // 2, ONE // 16
for name, x0, y0, d, sh, mi in (('key.txt', X0, Y0, D, 0, MAXIT), ('keyr.txt', -222314040971, 2102896030920, 4045, 10, 51)):
    with open(os.path.join(sys.argv[1], name), 'w', newline='\n') as f:
        for r in range(NY):
            for c in range(NX):
                cx, cy, x, y, it = x0 + c * d >> sh, y0 + r * d >> sh, 0, 0, 0
                while True:
                    xx, yy = x * x >> 31, y * y >> 31
                    if xx + yy > 4 * ONE:
                        v = (it << 4) + (int(m2_smooth.tab[xx + yy >> 28]) if sh else 0)
                        break
                    if it == mi:
                        v = 0xffff
                        break
                    x, y, it = xx - yy + cx, (x * y >> 30) + cy, it + 1
                f.write('%04x\n' % v)
