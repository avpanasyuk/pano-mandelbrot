"""Golden frames for rtl/mandel/renderer.v: the same fixed-point view arithmetic and zoom sequencer, bit for bit
(dive toward the target, surface below DMIN, snap back to the start view and take the next target).

usage: gen_frames.py <out.hex> <PW> <PH> <nframes> <D0> <C0X> <C0Y> [<DMIN>]   (hex, 35-bit two's complement)
One line per pixel in address order, frames concatenated: the 16-bit value the renderer writes (0xffff inside).
"""
import sys
from gen_vectors import iterate, wrap

TARGETS = [(0x7a0d046f1, 0x010dfabd6), (0x7f30f463c, 0x07a6798ad), (0x75fea5f85, 0x002934acb),
           (0x7a09a0275, 0x00e6cf41f), (0x72009d495, 0x000000000), (0x7eb6e235f, 0x084cefaa4),
           (0x0240f5537, 0x049de9601), (0x7981fbe99, 0x019c8720c)]       # renderer.v's tgt table
DMIN_DEFAULT = 0x100


def main(out, pw, ph, nframes, d0, c0x, c0y, dmin):
    d0, c0x, c0y = wrap(d0), wrap(c0x), wrap(c0y)
    d, cx, cy = d0, c0x, c0y
    tx, ty = (wrap(v) for v in TARGETS[0])
    level, surf, lfsr = 0, False, 0xACE1
    log = []
    with open(out, "w") as f:
        for _ in range(nframes):
            maxit = 64 + (level >> 1)
            xl = wrap(cx - wrap(d * (pw // 2)))
            py = wrap(cy - wrap(d * (ph // 2)))
            for _iy in range(ph):
                px = xl
                for _ix in range(pw):
                    n, inside = iterate(px, py, maxit)
                    f.write(f"{0xffff if inside else n:04x}\n")
                    px = wrap(px + d)
                py = wrap(py + d)
            log.append("surf" if surf else "dive")
            # S_STEP: the target table is indexed by lfsr before its update
            t_next = TARGETS[lfsr & 7]
            fb = ((lfsr >> 15) ^ (lfsr >> 13) ^ (lfsr >> 12) ^ (lfsr >> 10)) & 1
            lfsr = ((lfsr << 1) & 0xFFFF) | fb
            if not surf:
                if d > dmin:
                    d, cx, cy = wrap(d - (d >> 6)), wrap(cx - (wrap(cx - tx) >> 6)), wrap(cy - (wrap(cy - ty) >> 6))
                    level += 1
                else:
                    surf = True
            else:
                if d < d0:
                    d, cx, cy = wrap(d + (d >> 6)), wrap(cx + (wrap(cx - tx) >> 6)), wrap(cy + (wrap(cy - ty) >> 6))
                    level = max(level - 1, 0)
                else:
                    surf, d, cx, cy, level = False, d0, c0x, c0y, 0
                    tx, ty = (wrap(v) for v in t_next)
                    log.append("snap")
    print(f"{nframes} frames of {pw}x{ph} -> {out}: {' '.join(log)}")


if __name__ == "__main__":
    a = sys.argv
    main(a[1], int(a[2]), int(a[3]), int(a[4]), int(a[5], 16), int(a[6], 16), int(a[7], 16),
         int(a[8], 16) if len(a) > 8 else DMIN_DEFAULT)
