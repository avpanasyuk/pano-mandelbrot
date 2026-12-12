"""Tables for rtl/m2/m2_view.v and the static keyframe's parameters. usage: m2_tables.py <dir> [<width> <height>] (the display, default 1920 1080; writes frames.hex, phase.hex, hpan.hex, tpan.hex, tgt.hex, srgb.hex)
Record: e0x 39, e0y 39 (24 fraction bits), s 26 (2.24), width 10 (1/256), rec0 15, rec1 15; 32 scales from 1.0 to 1.53 (frames.hex, the static
picture), 4096 scales 1.53 * 2^(-k/8192) (phase.hex, m2_seq)."""
import os
import sys
import numpy as np
import m2_model as m

NX, NY = 2964, 1668
PIX, LINES = 1920, 1080                                     # default display


def record(s, pix=PIX, lines=LINES):
    si = int(round(s * (1 << 24)))
    e0 = [(n << 23) - d * si // 2 for n, d in ((NX, pix), (NY, lines))]
    width, base = int(round(s * 256)), si >> 16
    recs = [int(round(2 ** 30 / (width * h))) for h in (base, base + 1)]
    for e, n, d in ((e0[0], NX, pix), (e0[1], NY, lines)):
        assert e >= 0 and e + d * si <= n << 24
    return e0[0], e0[1], si, width, recs[0], recs[1]


# the drift of the view's centre (m2_seq): the targets, the widest view's centre, the share of the offset gone
# at a level's end (r = (1 - HEND) sqrt 2 per level)
with open(os.path.join(os.path.dirname(os.path.abspath(__file__)), 'm2_targets.txt')) as _f:        # units of 2^-31
    TARGETS = [tuple(int(v) / 2 ** 31 for v in ln.split()[:2]) for ln in _f]
assert len(TARGETS) == 128
C0 = (-0.6, 0.0)
HEND, FLAT = 0.33, 0.25
R = (1 - HEND) * 2 ** 0.5


def pan_h():
    """h at 4096 phases: level 0's, then the other levels'."""
    u = np.arange(4096) / 4096
    h = 1 - 2 ** (-u / 2) * R ** u
    slope = (1 - HEND) * (np.log(2) / 2 - np.log(R)) * (1 - FLAT)
    w = np.clip((u - FLAT) / (1 - FLAT), 0, 1)
    return np.concatenate((HEND * (3 * w ** 2 - 2 * w ** 3) + slope * (w ** 3 - w ** 2), h))


def pan_t(d0):
    """T of {target, level}: (x, y) in samples."""
    return [[((t[0] - C0[0]) / d0 * R ** l, (t[1] - C0[1]) / d0 * R ** l) for l in range(64)] for t in TARGETS]


def srgb():
    return np.floor(m.from_lin(np.arange(4096) / 4095) * 255 + 0.5).astype(int)


if __name__ == '__main__':
    pix, lines = (int(v) for v in sys.argv[2:4]) if len(sys.argv) > 2 else (PIX, LINES)
    with open(os.path.join(sys.argv[1], 'frames.hex'), 'w', newline='\n') as f:
        for k in range(32):
            v = 0
            for x, bits in zip(record(1.53 ** (k / 31), pix, lines), (39, 39, 26, 10, 15, 15)):
                assert 0 <= x < 1 << bits
                v = v << bits | x
            f.write('%036x\n' % v)
    with open(os.path.join(sys.argv[1], 'phase.hex'), 'w', newline='\n') as f:
        for k in range(4096):
            v = 0
            for x, bits in zip(record(1.53 * 2 ** (-k / 8192), pix, lines), (39, 39, 26, 10, 15, 15)):
                v = v << bits | x
            f.write('%036x\n' % v)
    # m2_seq: level 0 shows a 4.27 wide view at s = 1.53 on 1920 pixels; the same pitch for every display
    w0 = 4.27 / (1920 * 1.53) * 2 ** 41                     # 10 fraction bits more than the coordinates
    with open(os.path.join(sys.argv[1], 'tgt.hex'), 'w', newline='\n') as f:
        for x, y in TARGETS:
            f.write('%018x\n' % ((round(x * 2 ** 31) & (1 << 35) - 1) << 35 | round(y * 2 ** 31) & (1 << 35) - 1))
    h = np.rint(pan_h() * 2 ** 19).astype(int)
    assert h.min() >= 0 and h.max() < 1 << 18
    with open(os.path.join(sys.argv[1], 'hpan.hex'), 'w', newline='\n') as f:
        for v in h:
            f.write('%05x\n' % v)
    s = 1.53 * 2 ** (-np.arange(4096) / 8192)
    with open(os.path.join(sys.argv[1], 'tpan.hex'), 'w', newline='\n') as f:
        for row in pan_t(w0 / 2 ** 41):
            for l, xy in enumerate(row):
                q = [int(round(v * 256)) for v in xy]
                f.write('%010x\n' % ((q[0] & 0x7ffff) << 19 | q[1] & 0x7ffff))
                for v, d, n in ((q[0], pix, NX), (q[1], lines, NY)):                # the view stays inside the keyframe
                    assert abs(v) < 1 << 18
                    assert (abs(v) / 256 * h[4096 * (l > 0):][:4096] / 2 ** 19 < n / 2 - d / 2 * s - 2).all()
    print("DB0 = 45'h%09x, DB1 = 45'h%09x" % (round(w0), round(w0 / 2 ** 0.5)))
    with open(os.path.join(sys.argv[1], 'srgb.hex'), 'w', newline='\n') as f:
        for v in srgb():
            f.write('%02x\n' % v)
    # static keyframe: 0.01 wide about -0.7453 + 0.1127i, 4.31 fixed point
    d = round(0.01 / NX * 2 ** 31)
    x0, y0 = round(-0.7453 * 2 ** 31) - d * NX // 2, round(0.1127 * 2 ** 31) - d * NY // 2
    print("X0 = 35'h%09x, Y0 = 35'h%09x, D = 35'h%09x" % (x0 % (1 << 35), y0 % (1 << 35), d))
