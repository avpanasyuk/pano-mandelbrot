"""Sparse per-frame error and sharpness; the flicker column is between non-adjacent frames, ignore it."""
import sys
sys.path.insert(0, __import__("os").path.dirname(__import__("os").path.abspath(__file__)))
import numpy as np
import m2_model as m

dw, dh = 320, 180
t = complex(-0.743643887037151, 0.131825904205330)
w0 = 0.02
z = m.Zoom(t, t - complex(w0 * 0.37, w0 * dh / dw * 0.61), w0, dw, dh, 400)
keys = {}


def key(k):
    if k not in keys:
        keys[k] = m.Keyframe(z, k)
    return keys[k]


def model(f):
    k = int(f // m.HALF)
    img = key(k).box(z, f)
    a = (f - (k + 1) * m.HALF + m.FADE) / m.FADE
    return img if a <= 0 else (1 - a) * img + a * key(k + 1).box(z, f)


def grad(x):
    x = x.mean(axis=2)
    return np.sqrt((np.diff(x, axis=1) ** 2).mean() + (np.diff(x, axis=0) ** 2).mean())


print(' f    s  fade  rms   sharp model/ref   flicker(model-ref change)')
prev = None
for f in (0, 4, 8, 12, 15, 17, 19, 21, 22, 24, 28, 33):
    c, q = z.view(f)
    ref = m.to8(z.render(c, q, dw, dh, ss=6)).astype(float)
    mod = m.to8(model(f)).astype(float)
    e = mod - ref
    k = int(f // m.HALF)
    a = max(0.0, (f - (k + 1) * m.HALF + m.FADE) / m.FADE)
    fl = float('nan') if prev is None else np.sqrt(((e - prev) ** 2).mean())
    print('%2d %.3f %.2f %6.2f  %.3f  %6.2f' % (f, np.sqrt(2) * m.R ** (f - k * m.HALF), a, np.sqrt((e * e).mean()), grad(mod) / grad(ref), fl), flush=True)
    prev = e
