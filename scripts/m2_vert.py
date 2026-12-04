"""Row-serial vertical stage: is one multiply per sample enough? A keyframe row that straddles two output lines belongs to
both; with edge-to-edge footprints its two weights add up to exactly 256, so the second product is sample*256 - first.
Compares this against the direct three-row sum, bit for bit, and counts the rows read per output line.
usage: python m2_vert.py
"""
import numpy as np

rng = np.random.default_rng(2)
DH, W = 1080, 8
print('    s   rows/line mean  max   bits   lines differing from the direct sum')
for s, c0 in ((1.0, 0.0), (1.0, 0.37), (1.0001, 3.2), (1.2, 4.9), (2 ** .5, 1.1), (1.54, 2.6)):
    n = 1700
    si, e0 = int(round(s * (1 << 24))), int(round(c0 * (1 << 24)))
    e = np.clip((e0 + si * np.arange(DH + 1, dtype=np.int64)) >> 16, 0, n << W)
    row = rng.integers(0, 4096, (n, 8))
    direct = np.zeros((DH, 8), np.int64)
    for k in range(DH):
        for r in range(e[k] >> W, (e[k + 1] - 1 >> W) + 1):
            direct[k] += row[r] * (min(e[k + 1], (r + 1) << W) - max(e[k], r << W))
    out = np.zeros_like(direct)
    cur = np.zeros(8, np.int64)
    k, r, reads, per = 0, int(e[0] >> W), 0, []
    carry_r = None
    start = e[0]
    while k < DH:
        if r >= n:
            out[k:] = direct[k:]
            break
        # row r: part before e[k+1] goes to line k, the rest (if the row ends later) is line k+1's first part
        hi = (r + 1) << W
        first = max(e[k], r << W) == e[k] and (e[k] & 255) and r == e[k] >> W
        if first and carry_r == r:                       # already there: carried over from line k-1
            if e[k + 1] < hi:                            # s >= 1, so a row can never span three lines
                raise AssertionError('row spans three lines')
        else:
            w = min(e[k + 1], hi) - max(e[k], r << W)
            p = row[r] * w
            cur = cur + p
            reads += 1
            rest = row[r] * 256 - p
            if e[k + 1] < hi:
                if w + (hi - e[k + 1]) != 256:
                    rest = row[r] * (hi - e[k + 1])      # only the very first row, cut by e[0]
                out[k], cur, carry_r = cur, rest, r
                per.append(reads); reads = 0
                k += 1
                r += 1
                continue
        if e[k + 1] == hi:
            out[k], cur, carry_r = cur, np.zeros(8, np.int64), None
            per.append(reads); reads = 0
            k += 1
        r += 1
    print('%.4f   %.2f          %d   %4d     %d of %d' % (s, np.mean(per), max(per), int(out.max()).bit_length(), (out != direct).any(1).sum(), DH))
