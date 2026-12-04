"""Golden model for rtl/mandel/mandel_core.v: the same fixed-point arithmetic, bit for bit.

Writes vectors.hex, one line per pixel: cx cy expected_iter expected_inside (hex, W-bit two's complement).
Points mix a coarse grid over the whole set with a dense patch on the boundary, where the counts vary most.
"""
import random
import sys

W, FRAC, ITW = 35, 31, 16
MASK = (1 << W) - 1


def wrap(v, bits=W):
    v &= (1 << bits) - 1
    return v - (1 << bits) if v >> (bits - 1) else v


def iterate(cx, cy, maxit):
    zx = zy = 0
    n = 0
    while True:
        sxx = (zx * zx) >> FRAC
        syy = (zy * zy) >> FRAC
        if sxx + syy > (4 << FRAC):
            return n, 0
        if n == maxit:
            return n, 1
        zx, zy = wrap(sxx - syy + cx), wrap(((zx * zy) >> (FRAC - 1)) + cy)
        n += 1


def fx(v):
    return wrap(int(round(v * (1 << FRAC))))


def main(out, maxit, n_grid, n_edge, seed=1):
    rnd = random.Random(seed)
    pts = []
    for i in range(n_grid):
        for j in range(n_grid):
            pts.append((fx(-2.2 + 3.0 * i / (n_grid - 1)), fx(-1.5 + 3.0 * j / (n_grid - 1))))
    for _ in range(n_edge):                      # seahorse valley, around -0.745 + 0.11i
        pts.append((fx(-0.75 + 0.01 * rnd.random()), fx(0.10 + 0.01 * rnd.random())))
    pts.append((fx(1.9999), fx(1.9999)))         # escapes at once
    pts.append((fx(-2.0), 0))                    # on the set, exact
    with open(out, "w") as f:
        for cx, cy in pts:
            it, inside = iterate(cx, cy, maxit)
            f.write(f"{cx & MASK:09x} {cy & MASK:09x} {it:04x} {inside:x}\n")
    print(f"{len(pts)} vectors, maxit {maxit} -> {out}")


if __name__ == "__main__":
    main(sys.argv[1], int(sys.argv[2]), int(sys.argv[3]), int(sys.argv[4]))
