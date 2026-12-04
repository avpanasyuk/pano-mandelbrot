"""Search for dive targets. usage: m2_targets.py <out.txt> [<candidates>] -- each line: re im (units of 2^-31) score; m2_targets.txt is its output.
A candidate starts at a random point near the set's boundary and descends two levels at a time to a random pixel among the detailed ones
near the view's centre, down to level 34. It is then scored on the views a dive really shows (the drift keeps the target off the centre):
at every second level from 4 to 32 the share of grey-making detail, the share of pixels with a visible count step to their neighbour, the share inside, the contrast
of the counts, and the render time. The best are taken in order, skipping those whose level-16 view overlaps a taken one's and, per
starting cell, more than PERCELL, so that they differ. Needs numba."""
import sys
import numpy as np
from concurrent.futures import ProcessPoolExecutor
from numba import njit

U = 2.0 ** -31
D0 = 4.27 / (1920 * 1.53)
C0 = (-0.6, 0.0)
R = (1 - 0.33) * 2 ** 0.5
W, H = 160, 90
WANT, PERCELL = 128, 4


@njit(cache=True, fastmath=False)
def counts(x0, y0, dx, w, h, mi):
    n = np.empty((h, w), np.int32)
    for j in range(h):
        for i in range(w):
            cx, cy, x, y, k = x0 + (i + .5 - w / 2) * dx, y0 + (j + .5 - h / 2) * dx, 0.0, 0.0, 0
            while k < mi:
                xx, yy = x * x, y * y
                if xx + yy > 4:
                    break
                x, y = xx - yy + cx, 2 * x * y + cy
                k += 1
            n[j, i] = k
    return n


def view(tx, ty, l, w=W, h=H):
    """Counts at the start of level l, with the drift's offset, over the 1920 x 1080 screen."""
    d = D0 / 2 ** (l / 2)
    cx, cy = tx - (tx - C0[0]) / D0 * R ** l * d, ty - (ty - C0[1]) / D0 * R ** l * d
    return counts(cx, cy, d * 1.53 * 1920 / w, w, h, 96 + 24 * l)


def mush(tx, ty, l):
    """Share of neighbouring samples, at the panel's real pitch, whose colours are over a sixth of the palette apart: the box filter makes
    grey of them (0.11 crisp, 0.18 fine, 0.29 mush)."""
    d = D0 / 2 ** (l / 2)
    cx, cy = tx - (tx - C0[0]) / D0 * R ** l * d, ty - (ty - C0[1]) / D0 * R ** l * d
    v = []
    for j in range(-4, 5):
        for i in range(-7, 8):
            a = np.abs(np.diff(counts(cx + i * 190 * d, cy + j * 170 * d, d * 1.4, 12, 12, 96 + 24 * l).astype(float), axis=1)) % 48
            v.append((np.minimum(a, 48 - a) > 8).mean())
    return np.mean(v)


def candidate(seed):
    r = np.random.default_rng(seed)
    while True:                                                  # a start on the boundary
        x, y = r.uniform(-1.9, 0.45), r.uniform(-1.12, 1.12)
        n = counts(x, y, 0.02 / 16, 16, 16, 300)
        if 0.1 < (n == 300).mean() < 0.7:
            break
    sx, sy = x, y
    for l in range(8, 36, 2):
        d = D0 / 2 ** (l / 2) * 1.53 * 1920 / W
        mi = 96 + 24 * l
        n = counts(x, y, d, W, H, mi)
        g = np.log(n + 8.0)
        e = np.zeros_like(g)
        e[1:-1, 1:-1] = np.abs(g[1:-1, 2:] - g[1:-1, :-2]) + np.abs(g[2:, 1:-1] - g[:-2, 1:-1])
        e[n == mi] = 0
        e[:H // 4], e[-(H // 4):], e[:, :W // 4], e[:, -(W // 4):] = 0, 0, 0, 0
        t = np.percentile(e, 97)
        jj = np.argwhere((e >= t) & (e > 0))
        if not len(jj):
            return None
        j, i = jj[r.integers(len(jj))]
        x, y = x + (i + .5 - W / 2) * d, y + (j + .5 - H / 2) * d
    x, y = round(x / U), round(y / U)
    sc = []
    for l in range(4, 33, 2):
        mi = 96 + 24 * l
        n = view(x * U, y * U, l)
        ins = (n == mi).mean()
        out = n[n < mi]
        if len(out) < 100:
            return None
        g = np.log(n + 8.0)
        edge = (np.abs(np.diff(g, axis=1)) > 0.02).mean()
        p = np.percentile(out, (5, 95))
        con = np.log((p[1] + 8) / (p[0] + 8))
        if l >= 8 and (n.mean() > 420 or ins > 0.75):
            return None
        if l >= 10 and (edge < 0.15 or edge > 0.85 or ins > 0.5):
            return None
        if l >= 10:
            sc.append(min(con, 1.6) / 1.6 - abs(edge - 0.45) - 0.5 * ins)
    s, worst = min(sc) + np.mean(sc), 0
    if s < 0.6:
        return None
    for l in range(32, 8, -2):
        worst = max(worst, mush(x * U, y * U, l))
        if worst > 0.17:
            return None
    return s - 3 * worst, x, y, sx, sy


if __name__ == '__main__':
    N = int(sys.argv[2]) if len(sys.argv) > 2 else 4000
    counts(0., 0., .01, 4, 4, 10)
    with ProcessPoolExecutor(16) as ex:
        c = sorted([v for v in ex.map(candidate, range(N), chunksize=8) if v], reverse=True)
    print(N, 'candidates,', len(c), 'pass; scores', [round(v[0], 2) for v in c[::max(1, len(c) // 10)]])
    taken, cell = [], {}
    sep = D0 / 2 ** 8 * 1920 * 1.53
    for v in c:
        k = (int(v[3] // 0.08), int(abs(v[4]) // 0.08))
        if cell.get(k, 0) >= PERCELL or any(abs(v[1] - t[1]) * U < sep and abs(abs(v[2]) - abs(t[2])) * U < sep for t in taken):
            continue
        cell[k] = cell.get(k, 0) + 1
        taken.append(v)
        if len(taken) == WANT:
            break
    print(len(taken), 'taken from', len(cell), 'cells, lowest score %.2f' % taken[-1][0])
    with open(sys.argv[1], 'w', newline='\n') as f:
        for v in taken:
            f.write('%d %d %.2f\n' % (v[1], v[2], v[0]))
