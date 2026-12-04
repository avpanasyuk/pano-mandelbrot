"""Software model of the M2 display path (docs/m2-keyframes.md): half-octave keyframes, box-filtered downscale per
frame, crossfade at the switch. Writes the model's zoom and M1's (point-sampled, 5x enlarged) as videos, and prints
each frame's error against a supersampled reference over a window around a keyframe switch.

usage: python m2_model.py [--out DIR] [--scale 0.5] [--halves 8] [--ref-frames 14]
"""
import argparse
import os

import imageio.v2 as imageio
import numpy as np

R = 63.0 / 64.0                        # per-frame zoom (M1's d -= d/64)
HALF = 0.5 * np.log(2) / np.log(1 / R)  # frames per half-octave, 22.0
F = 2 ** 0.125                         # keyframe margin: the fade spans the half-octave's last quarter
FADE = HALF / 4


def escape(cre, cim, maxit):
    """Smooth escape count mu (NaN = inside) for a grid of points."""
    c = cre + 1j * cim
    z = np.zeros_like(c)
    mu = np.full(c.shape, np.nan)
    live = np.ones(c.shape, bool)
    idx = np.flatnonzero(live)
    cf, zf = c.ravel(), z.ravel()
    muf = mu.ravel()
    for n in range(maxit):
        zi = zf[idx] * zf[idx] + cf[idx]
        zf[idx] = zi
        out = (zi.real * zi.real + zi.imag * zi.imag) > 256.0
        if out.any():
            o = idx[out]
            muf[o] = n + 1 - np.log2(np.log2(np.abs(zf[o])) )
            idx = idx[~out]
        if idx.size == 0:
            break
    return muf.reshape(c.shape)


def to_lin(v):
    """sRGB (IEC 61966-2-1) code 0..1 to linear light; its linear toe keeps 12-bit linear codes fine near black."""
    return np.where(v <= 0.04045, v / 12.92, ((np.maximum(v, 0) + 0.055) / 1.055) ** 2.4)


def from_lin(x):
    x = np.clip(x, 0, 1)
    return np.where(x <= 0.0031308, 12.92 * x, 1.055 * x ** (1 / 2.4) - 0.055)


def colour(mu, period=48.0):
    """Linear-light RGB from the smooth count; inside is black."""
    ph = mu[..., None] / period + np.array([0.0, 0.33, 0.67])
    rgb = to_lin(0.5 + 0.5 * np.cos(2 * np.pi * ph))
    rgb[np.isnan(mu)] = 0.0
    return rgb


def to8(lin):
    return (from_lin(lin) * 255 + 0.5).astype(np.uint8)


class Zoom:
    def __init__(self, t, c0, w0, dw, dh, maxit):
        self.t, self.c0, self.w0, self.dw, self.dh, self.maxit = t, c0, w0, dw, dh, maxit

    def view(self, f):
        """Top-left corner (complex, imag grows downward) and pixel pitch of frame f."""
        k = R ** f
        return self.t + (self.c0 - self.t) * k, self.w0 * k / self.dw

    def render(self, corner, pitch, nx, ny, ss=1):
        x = (np.arange(nx * ss) + 0.5) / ss
        y = (np.arange(ny * ss) + 0.5) / ss
        mu = escape(corner.real + pitch * x[None, :], corner.imag + pitch * y[:, None],
                    self.maxit)
        rgb = colour(mu)
        return rgb.reshape(ny, ss, nx, ss, 3).mean(axis=(1, 3))


class Keyframe:
    """Keyframe k covers F x the view of frame k*HALF about the target, at sqrt2 x display density."""

    def __init__(self, z, k):
        f = k * HALF
        corner, q = z.view(f)
        self.corner = z.t + (corner - z.t) * F
        self.pitch = q / np.sqrt(2)
        self.nx = int(np.ceil(z.dw * np.sqrt(2) * F))
        self.ny = int(np.ceil(z.dh * np.sqrt(2) * F))
        rgb = z.render(self.corner, self.pitch, self.nx, self.ny)
        self.sat = np.zeros((self.ny + 1, self.nx + 1, 3))
        self.sat[1:, 1:] = rgb.cumsum(0).cumsum(1)

    def box(self, z, f):
        """Frame f as the exact area average of the keyframe over each display pixel's footprint."""
        corner, q = z.view(f)
        u = (corner.real + q * np.arange(z.dw + 1) - self.corner.real) / self.pitch
        v = (corner.imag + q * np.arange(z.dh + 1) - self.corner.imag) / self.pitch
        assert u[0] >= -1e-6 and u[-1] <= self.nx + 1e-6 and v[0] >= -1e-6 and v[-1] <= self.ny + 1e-6, \
            f"frame {f} leaves the keyframe"
        # the integral of a piecewise-constant image is bilinear between its sample corners: interpolate the SAT
        s = self._interp(self.sat, u, axis=1)
        s = self._interp(s, v, axis=0)
        a = s[1:, 1:] - s[:-1, 1:] - s[1:, :-1] + s[:-1, :-1]
        return a / ((q / self.pitch) ** 2)

    @staticmethod
    def _interp(a, x, axis):
        x = np.clip(x, 0, a.shape[axis] - 1)
        i = np.minimum(np.floor(x).astype(int), a.shape[axis] - 2)
        w = (x - i)[:, None, None] if axis == 0 else (x - i)[None, :, None]
        lo, hi = np.take(a, i, axis=axis), np.take(a, i + 1, axis=axis)
        return lo + (hi - lo) * w


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--out", default=r"D:\WORK\FPGA\m2model")
    ap.add_argument("--scale", type=float, default=0.5, help="display = 1920x1080 x scale")
    ap.add_argument("--halves", type=int, default=8, help="half-octaves to render")
    ap.add_argument("--ref-frames", type=int, default=14, help="reference frames around the first switch")
    ap.add_argument("--maxit", type=int, default=1500)
    a = ap.parse_args()
    os.makedirs(a.out, exist_ok=True)

    dw, dh = int(1920 * a.scale), int(1080 * a.scale)
    t = complex(-0.743643887037151, 0.131825904205330)   # seahorse valley
    w0 = 0.02
    z = Zoom(t, t - complex(w0 * 0.37, w0 * dh / dw * 0.61), w0, dw, dh, a.maxit)

    keys = {}

    def key(k):
        if k not in keys:
            keys[k] = Keyframe(z, k)
            for old in [j for j in keys if j < k - 1]:
                del keys[old]
        return keys[k]

    def model(f):
        k = int(f // HALF)
        img = key(k).box(z, f)
        a_ = (f - (k + 1) * HALF + FADE) / FADE
        if a_ > 0:
            img = (1 - a_) * img + a_ * key(k + 1).box(z, f)
        return img

    def m1(f):
        corner, q = z.view(f)
        sx = dw // 5
        small = z.render(corner, q * 5, sx, dh // 5)
        return np.repeat(np.repeat(small, 5, 0), 5, 1)

    nfr = int(a.halves * HALF)
    with imageio.get_writer(os.path.join(a.out, "m2_model.mp4"), fps=60, quality=9) as vm, \
         imageio.get_writer(os.path.join(a.out, "m1_baseline.mp4"), fps=60, quality=9) as v1:
        for f in range(nfr):
            vm.append_data(to8(model(f)))
            v1.append_data(to8(m1(f)))

    # error against a 4x4-supersampled reference around the first switch (frame HALF), in 8-bit sRGB levels
    f0 = int(HALF - a.ref_frames // 2)
    print("frame  s_K    fadeK+1  rms_model  rms_m1  flick_model  flick_m1")
    prev = None
    for f in range(f0, f0 + a.ref_frames):
        corner, q = z.view(f)
        ref = to8(z.render(corner, q, dw, dh, ss=4)).astype(float)
        em = to8(model(f)).astype(float) - ref
        e1 = to8(m1(f)).astype(float) - ref
        k = int(f // HALF)
        s = np.sqrt(2) * R ** (f - k * HALF)
        fa = max(0.0, (f - (k + 1) * HALF + FADE) / FADE)
        rm, r1 = np.sqrt((em ** 2).mean()), np.sqrt((e1 ** 2).mean())
        if prev is None:
            fm = f1 = float("nan")
        else:
            fm = np.sqrt(((em - prev[0]) ** 2).mean())
            f1 = np.sqrt(((e1 - prev[1]) ** 2).mean())
        print(f"{f:5d}  {s:5.3f}  {fa:6.3f}  {rm:9.2f}  {r1:6.2f}  {fm:11.2f}  {f1:8.2f}")
        prev = (em, e1)
        if f == f0:
            imageio.imwrite(os.path.join(a.out, f"ref_{f}.png"), ref.astype(np.uint8))
            imageio.imwrite(os.path.join(a.out, f"model_{f}.png"), to8(model(f)))
            imageio.imwrite(os.path.join(a.out, f"m1_{f}.png"), to8(m1(f)))


if __name__ == "__main__":
    main()
