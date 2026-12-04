"""Crossfade lengths compared at full size: one zoom rendered with a cut, a 2-frame and a 5.5-frame fade, as videos, and
the change between the two keyframes' pictures of the same frame (the jump a cut shows) against the ordinary
frame-to-frame change. usage: python m2_fade.py [--scale 1.0] [--halves 5]
"""
import argparse
import os
from concurrent.futures import ProcessPoolExecutor

import imageio.v2 as imageio
import numpy as np

import m2_model as m

FADES = {'cut': 0.0, 'fade2': 2.0, 'fade5p5': m.FADE}


def zoom(scale, maxit):
    dw, dh = int(1920 * scale), int(1080 * scale)
    t = complex(-0.743643887037151, 0.131825904205330)
    w0 = 0.02
    return m.Zoom(t, t - complex(w0 * 0.37, w0 * dh / dw * 0.61), w0, dw, dh, maxit)


def make(args):
    scale, maxit, k = args
    return m.Keyframe(zoom(scale, maxit), k)


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument('--out', default=r'D:\WORK\FPGA\m2model')
    ap.add_argument('--scale', type=float, default=1.0)
    ap.add_argument('--halves', type=int, default=5)
    ap.add_argument('--maxit', type=int, default=1000)
    ap.add_argument('--workers', type=int, default=4)
    a = ap.parse_args()
    os.makedirs(a.out, exist_ok=True)
    z = zoom(a.scale, a.maxit)
    with ProcessPoolExecutor(a.workers) as ex:
        keys = list(ex.map(make, [(a.scale, a.maxit, k) for k in range(a.halves + 1)]))
    print('keyframes %d x %d' % (keys[0].nx, keys[0].ny), flush=True)
    wr = {n: imageio.get_writer(os.path.join(a.out, f'm2_{n}.mp4'), fps=60, quality=9, macro_block_size=8) for n in FADES}
    print(' f   s     step(shown K)   jump K->K+1   (rms in 8-bit levels; only frames of the last quarter)')
    prev = None
    for f in range(int(a.halves * m.HALF)):
        k = int(f // m.HALF)
        end = (k + 1) * m.HALF
        base = keys[k].box(z, f)
        nxt = keys[k + 1].box(z, f) if f > end - m.FADE else None
        for n, length in FADES.items():
            al = 0.0 if nxt is None or length == 0 else min(1.0, max(0.0, (f - end + length) / length))
            wr[n].append_data(m.to8(base if al == 0 else (1 - al) * base + al * nxt))
        b8 = m.to8(base).astype(float)
        if nxt is not None:
            jump = np.sqrt(((m.to8(nxt).astype(float) - b8) ** 2).mean())
            step = float('nan') if prev is None else np.sqrt(((b8 - prev) ** 2).mean())
            print('%3d  %.3f  %8.2f  %8.2f' % (f, np.sqrt(2) * m.R ** (f - k * m.HALF), step, jump), flush=True)
        prev = b8
    for w in wr.values():
        w.close()


if __name__ == '__main__':
    main()
