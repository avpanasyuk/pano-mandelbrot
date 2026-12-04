"""Integer model of the M2 resampler, compared with m2_model's exact box filter on real keyframes: which widths are
enough for the RTL. Edge positions are fixed point with W fraction bits; a sample's weight is the overlap of its cell
with the footprint, i.e. a difference of edges, so each footprint's weights sum to exactly its (quantised) width.
Colours are P-bit linear light, the vertical sums are cut to V bits, 1/(s*s) is one N-bit constant per frame.

usage: python m2_fixed.py [--scale 0.5]
"""
import argparse

import numpy as np

import m2_model as m


def weights(edges, n, w, width):
    """First sample and the per-sample weights (W bits) of every footprint; width: one fixed width, or None = edge to edge."""
    one = 1 << w
    lo = edges[:-1]
    hi = edges[1:] if width is None else np.minimum(lo + width, n << w)
    i0 = lo >> w
    k = int((((hi - 1) >> w) - i0).max()) + 1
    out = np.zeros((len(lo), k), np.int64)
    for j in range(k):
        a = np.maximum(lo, (i0 + j) * one)
        b = np.minimum(hi, (i0 + j + 1) * one)
        out[:, j] = np.maximum(b - a, 0)
    idx = np.minimum(i0[:, None] + np.arange(k), n - 1)
    return idx, out


def box_int(rgb, key, z, f, p, w, v, nb, acc, fixed):
    """Displayed frame f in 8-bit sRGB. acc: fraction bits of the per-line/per-pixel edge accumulators."""
    corner, q = z.view(f)
    s = q / key.pitch
    si = int(round(s * (1 << acc)))

    def edges(c0, n, lim):
        e0 = int(round(c0 * (1 << acc)))
        e = (e0 + si * np.arange(n + 1, dtype=np.int64)) >> (acc - w)
        return np.clip(e, 0, lim << w)

    u = edges((corner.real - key.corner.real) / key.pitch, z.dw, key.nx)
    vv = edges((corner.imag - key.corner.imag) / key.pitch, z.dh, key.ny)
    col = np.rint(np.clip(rgb, 0, 1) * ((1 << p) - 1)).astype(np.int64)
    width = int(round(s * (1 << w))) if fixed else None
    sq = (width / (1 << w)) if fixed else s
    iy, wy = weights(vv, key.ny, w, width)
    vert = sum(col[iy[:, j]] * wy[:, j][:, None, None] for j in range(wy.shape[1]))   # P + W + 1 bits
    cut = p + w + 1 - v
    vert = vert >> cut if cut > 0 else vert
    cut = max(cut, 0)
    ix, wx = weights(u, key.nx, w, width)
    hor = sum(vert[:, ix[:, j]] * wx[:, j][None, :, None] for j in range(wx.shape[1]))
    rec = int(round((1 << nb) / (sq * sq)))                                              # 1/(s*s), <= 1
    lin = hor * rec / float(1 << (nb + 2 * w - cut)) / ((1 << p) - 1)
    return m.to8(lin), wy.shape[1], wx.shape[1]


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument('--scale', type=float, default=0.5)
    ap.add_argument('--maxit', type=int, default=600)
    a = ap.parse_args()
    dw, dh = int(1920 * a.scale), int(1080 * a.scale)
    t = complex(-0.743643887037151, 0.131825904205330)
    w0 = 0.02
    z = m.Zoom(t, t - complex(w0 * 0.37, w0 * dh / dw * 0.61), w0, dw, dh, a.maxit)
    key = m.Keyframe(z, 0)
    rgb = z.render(key.corner, key.pitch, key.nx, key.ny)
    frames = [0, 3, 7, 11, 16, 21]
    ref = {f: m.to8(key.box(z, f)).astype(int) for f in frames}
    prev_ref = {f: m.to8(key.box(z, f + 1)).astype(int) for f in frames}
    print('keyframe %dx%d; error in 8-bit sRGB levels, worst over frames %s' % (key.nx, key.ny, frames))
    print(' P  W   V  N acc | rms   max | rms of the frame-to-frame error change | samples v,h')
    for fixed, p, w, v, nb, acc in ((0, 12, 8, 40, 18, 26), (0, 12, 6, 40, 18, 26), (1, 16, 10, 40, 18, 26),
                                    (1, 12, 8, 40, 18, 26), (1, 12, 7, 40, 18, 26), (1, 12, 6, 40, 18, 26),
                                    (1, 12, 5, 40, 18, 26), (1, 12, 4, 40, 18, 26), (1, 12, 8, 16, 14, 24),
                                    (1, 12, 8, 14, 14, 24), (1, 10, 8, 16, 14, 24), (1, 12, 6, 16, 14, 24)):
        rms, mx, fl = 0, 0, 0
        for f in frames:
            o, kv, kh = box_int(rgb, key, z, f, p, w, v, nb, acc, fixed)
            o2, _, _ = box_int(rgb, key, z, f + 1, p, w, v, nb, acc, fixed)
            e, e2 = o.astype(int) - ref[f], o2.astype(int) - prev_ref[f]
            rms, mx = max(rms, np.sqrt((e * e).mean())), max(mx, abs(e).max())
            fl = max(fl, np.sqrt(((e2 - e) ** 2).mean()))
        print('%s %2d %2d %3d %2d %3d | %.2f %4d | %.2f | %d,%d' % ('fix' if fixed else 'e2e', p, w, v, nb, acc, rms, mx, fl, kv, kh), flush=True)


if __name__ == '__main__':
    main()
