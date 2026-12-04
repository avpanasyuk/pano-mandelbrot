# M2: native-1080p Mandelbrot zoom from DDR2 keyframes

## Why

M1 renders 384×216 into block RAM and shows it 5× enlarged. A fractal sampled that coarsely aliases: as the view
moves, every frame resamples the boundary's detail differently, and the enlarged pixels flicker. The cure is more
samples per displayed pixel, not interpolation.

Rendering every displayed frame at 1920×1080 is out of reach. 16 cores at 150 MHz give 2.4 G iterations/s, which at
1080p60 (124 M pixels/s) is about 19 iterations per pixel. The deep frames need up to ~430.

## Idea

Consecutive frames of a zoom are scaled copies of one image. So render a **keyframe** once per half zoom octave at
more than display resolution, hold it in DDR2, and make every displayed frame of that half-octave by **area-filtered
downscaling** of the keyframe. The display never magnifies a sample, and each displayed pixel averages one to two
samples (colour computed per sample, then averaged), so the boundary detail is filtered rather than aliased.

The zoom in M1 (d -= d/64, c -= (c - t)/64 per frame) is a zoom about the target t at a **fixed screen position**:
(t - c)/d is invariant. So every displayed frame of an octave is an axis-aligned rectangle of the keyframe,
shrinking about one fixed point. The resampler needs only a start corner and a scale per frame.

## Numbers

| quantity | value |
|---|---|
| display | 1920×1080 at 60 Hz, 148.5 MHz pixel clock |
| keyframe scale s (keyframe px per display px) | runs from √2 down to 1 over a half-octave |
| crossfade margin F (keyframe covers F × its half-octave's start view) | 2^0.125 = 1.09: the fade spans the last quarter of the half-octave |
| keyframe size | 1920·√2·F × 1080·√2·F = 2961×1665 ≈ 4.93 M px |
| keyframe word | 16 bit: escape count, 12.4 fixed, 0xFFFF = inside |
| keyframe storage | 9.9 MB |
| zoom rate (M1's) | 1/64 per frame: one half-octave per 22 frames (0.37 s) |
| render budget at that rate | 2.4 G iter/s × 0.37 s / 4.93 M px ≈ 180 iterations per pixel on average |
| DDR2 | two MT47H32M16 x16, 64 MB each, each on its own MCB; 625 Mb/s on the -2 part = 1.25 GB/s peak per chip |

Half-octave keyframes beat octave keyframes on every count: two of them per octave hold 9.9 M px against one 11.7 M
px keyframe, so the render budget rises (180 against 150 iterations per pixel); the peak read halves (s² ≤ 2 against
4); and the incoming keyframe is shown at s ≤ 1.54, so the fade needs no mip copy.

The render budget, not bandwidth, is the binding constraint. At maxit 64 a keyframe takes 4.93 M × 64 / 2.4 G =
0.13 s, 2.8× inside its 0.37 s; at maxit 430 it takes 0.88 s, 2.4× over. So the zoom rate is a controlled state,
never a stall: the sequencer sets the rate from the renderer's progress through K+2, so the zoom slows smoothly as
depth grows. Supersampling is one more consumer of the same budget: 2×2 on the pixels where the previous
keyframe's count gradient is high (the boundary band, where the aliasing is), as far as the rate control allows.
A whole keyframe at 2×2 does not fit even at the shallow end if every pixel costs maxit (4.93 M × 64 × 4 / 2.4 G =
0.53 s), while a quarter of it does.

What the filter does and does not fix: within a half-octave the displayed frame is a box-filtered view of one fixed
image, a continuous function of the scale, so there is no frame-to-frame flicker; the keyframe's own spatial
aliasing (point-sampled at ≥ display density) remains, zooming smoothly, and is what the shallow-end supersampling
reduces. The only temporal change is the keyframe switch, hidden by the fade.

## Pipeline

1. **Renderer** (the M1 cores and dispatcher). It renders keyframe K+2 in raster order. A small reorder buffer
   (results come back out of order by at most the in-flight depth) turns the results into line bursts on an MCB
   write port.
2. **Placement.** Three keyframes are live: K (showing), K+1 (fading in at the half-octave's end), K+2
   (rendering). Every keyframe is striped across both chips, even lines on A and odd on B, so each chip carries
   half of every stream (and the two adjacent rows a display line needs come from different chips) and a render write never competes for one chip alone.
3. **Resampler** (pixel clock domain). Per output line it reads the s (1–1.54) keyframe rows that line covers, in
   long sequential bursts on an MCB read port per chip, into a line FIFO deep enough (several keyframe rows) to
   ride out refresh and write bursts. It accumulates them vertically with fractional row weights into a column
   buffer in BRAM, then does a horizontal area average with fractional edge weights (two input pixels per clock at most; integer taps would snap as the footprint crosses a sample and break the continuity below) and the existing
   Chrontel path. Colour is computed per keyframe sample (palette lookup in linear light) before averaging,
   because averaging escape counts is meaningless; the 12.4 smooth count is what keeps colour bands from
   crawling under the zoom, so smooth colouring is part of M2, not a later polish.

## Bandwidth

- Peak outside the fade: K at s = √2: 2.07 M px × 2 × 2 B × 60 = 0.50 GB/s.
- Peak in the fade: K at s ≤ 1.09 plus K+1 at s ≤ 1.54: 2.07 M × (1.19 + 2.37) × 2 B × 60 = 0.88 GB/s.
- Striped, that is ≤ 0.44 GB/s per chip, about a third of the 1.25 GB/s peak, leaving room for refresh, bank
  turnaround and the render write. The traffic generator's read-plus-write throughput on this board is measured
  before the resampler is designed against it.
- Renderer writes: 9.9 MB per 0.37 s = 27 MB/s, negligible.

## Precision

M1's 35-bit fixed point (31 fractional bits) zooms to d = 2^-23 at 384 px across. A keyframe 2961 px across at the
same view width has a 7.7× finer pitch, ~2^-25.9, which leaves ~5 guard bits instead of 8: the same zoom depth
holds. Deeper zoom is a separate decision: wider brute-force cores cost DSPs (three limbs per multiplier, core
count down 2–3×), and the published route is perturbation against one high-precision reference orbit. Either way
it changes how the escape count is computed, not the keyframe word or anything downstream of it.
Framed by depth on screen: at the same minimum pitch d the 1080p view is 1920·d wide against M1's 384·d, so with
35-bit cores the zoom reaches 5× (2.3 octaves) less apparent depth than M1.

## Widths

M1's renderer ids are 17 bits (`renderer.v` IDW, the result FIFO head `{inside, id, iter}`). A keyframe has 4.93 M
px, so the id and the FIFO head grow by 6 bits. The reorder buffer holds the line being assembled and the next,
with a base id; a result's column is id − base. The in-flight window (16 cores × 11 = 176 px) is far inside a line,
so a result is never more than one line behind. The keyframe line stride is padded to 3072 px (1 KB-aligned DDR2
rows, +3.8 % storage).

## Order of work

1. DDR2 bring-up: MIG's MCB controllers for both chips at 625 Mb/s, with the traffic generator's pass or fail on the
   LEDs (`rtl/ddr/ddr_test.v`, `scripts/mig_gen.sh`); then its throughput under a read-plus-write mix.
2. Software model of the display path on real keyframes (Python, frames written to video): kernel, fade length,
   smooth palette; it fixes the resampler's arithmetic before any RTL and is its golden model.
3. Resampler from a static test keyframe written once into DDR2: display quality and bandwidth on hardware.
4. Renderer to DDR2 with the reorder buffer and smooth counts; keyframe sequencing and the crossfade.
5. Deeper zoom (perturbation or wider cores), if wanted.

## Open questions for review

- Area filter of width s in each direction, or a better kernel at the same cost?
- Fade length (the last quarter of each half-octave), or a different way to hide the keyframe switch?
- Anything in the MCB arbitration (one read and one write port per chip, round-robin) that breaks the display's
  real-time read?

## Resampler arithmetic (measured, `scripts/m2_fixed.py`)

Integer box filter against the exact one (960×540, one keyframe, six frames across a half-octave; 8-bit sRGB levels;
the crossfade is not modelled). P = bits per linear colour channel, W = fraction bits of the footprint edges,
V = bits kept after the vertical sum, N = bits of 1/s².

| P | W | V | N | rms | max |
|---|---|---|---|---|---|
| 16 | 10 | 40 | 18 | 0.19 | 9 |
| 12 | 8 | 40 | 18 | 0.55 | 20 |
| 12 | 8 | 14 | 14 | 0.58 | 20 |
| 10 | 8 | 16 | 14 | 0.99 | 20 |
| 12 | 6 | 16 | 14 | 1.06 | 41 |
| 12 | 4 | 40 | 18 | 4.16 | 92 |

Edge precision W dominates, then P. Working choice: W = 8, P = 12, V = 14 to 16, N = 14, edge accumulators with 24
fraction bits. Making every footprint one constant width instead of edge-to-edge changes the rms by 0.02: no
measurable gain. A footprint covers at most 3 samples in each direction.

**Sample rate:** per output line of 2200 clocks the fade needs 1920 × 1.54² = 4553 samples of K+1 and
1920 × 1.09² = 2281 of K: 3.11 samples per pixel clock on average, each with its own palette lookup. So the palette
and first filter stage need four lanes at 148.5 MHz (or a faster clock); the "two input pixels per clock" above holds
only for a horizontal stage that runs after the vertical sum. The renderer uses 160 of 180 DSPs, so the weights
multiply in LUTs.

## Review of the structure (consult, muse; 2026-11-23) and what the model says

- Agreed: vertical stage first, four lanes at 148.5 MHz, one engine shared by the two keyframes in the fade (the average is
  1709 of 2200 clocks per line, but a line that needs two new rows of both streams needs about 2500, so the output lines need
  elastic buffering), one row and column of margin, saturating edge accumulators, a hard cut instead of the fade for bring-up.
- Rejected: blending K and K+1 in one column accumulator (their pitches differ by √2, so their columns do not line up);
  "the box is s/√2 display pixels" (a footprint is always exactly one display pixel).
- Measured (`scripts/m2_pulse.py`, 320×180, 12 frames, 6×6-supersampled reference): image gradient over the reference's is
  1.385 → 1.411 from s = 1.41 to 1.12, so sharpness barely moves within a half-octave; in the fade it falls to 1.12 and
  returns to 1.35 (rms error 30 → 21 → 26.5). The fade mixes two differently aliased images and softens the picture for a
  few frames every 22. A continuous fade (both keyframes always mixed) would even it out at the price of F = √2.
  He saw no flicker in `m2_model.mp4`, which contains this fade.
- Smooth count with the core's |z|² > 4 bailout (`scripts/m2_bailout.py`): mean −0.016, std 0.08, range −0.29 to +0.16 counts
  against a huge bailout (|z|² > 16: std 0.007). Not a constant offset; 0.3 of a 48-count palette period is under 1 % of it.
  The core's ±8 format caps the bailout.

## Palette and transfer curve (measured)

`rtl/m2/m2_palette.v`: 1024-entry table, no interpolation. The palette and the output encoder both use the sRGB curve
(`m2_model.to_lin` / `from_lin`): its linear toe keeps 12-bit linear codes fine near black. Error in 8-bit levels, each cut
alone: count to 1/16: max 0.52; linear light to 12 bits: 0.40 (4.24 with a pure 2.2 power); count + phase + 12 bits: 1.46.
The resampler table above was measured with the 2.2 power curve.

## Row reader and timing

- `rtl/m2/m2_rowread.v`: even keyframe rows in chip A, odd in chip B, 6144 bytes per row slot. Each chip has its own fetch engine
  and one-row buffer, and the next row is prefetched from the other chip. Fetching one row at a time underran in simulation: with
  64 words outstanding per port the round trip, not the byte rate, sets the pace.
- The MCB user ports run on the pixel clock (asynchronous to the memory clock, UG388 p. 39). Their flags and read data are
  registered before any logic: the MCBs sit at the die edge and `cmd_full` needs 3.4 ns of routing in the placed design.
- `m2_resample` beside the 16 cores (no palette, reader or MIG): all constraints met, worst slack 0.33 ns on the pixel clock,
  175 of 180 DSP48A1, 194 RAMB16. The whole design with all blocks has not been built.
- `scripts/m2_sims.sh` simulates the display path (`m2_view`) for 20 full lines at s = 1.53, bit-exact against the model.

## Choices not taken

- Folding 1/s² into the weights: interior samples would then need a multiply.
- A smoothstep fade curve: an open option, not tried.

## Write load beside the display (measured on the board, 2026-11-23, `m2_wload`, m2_top WTEST = 1)

Each chip takes masked single-word writes, one sample each, scrambled within 32 samples (near-raster order), while the display
reads its keyframe; 2^21 samples are then read back and compared. Periods in clocks per write and chip at 148.6 MHz:

| period | 44 | 22 | 16 | 11 | 8 | 6 | 5 | 4 |
|---|---|---|---|---|---|---|---|---|
| writes/s and chip, millions | 3.4 | 6.8 | 9.3 | 13.5 | 18.6 | 24.8 | 29.7 | 37.2 |
| display fault | no | no | no | no | not visible | not visible | not visible | not visible |
| writes over 64 behind (sticky) | no | no | no | no | yes | masked by the sticky flag from 8 on | same | same |
| sample read back wrong | no | no | no | no | no | no | no | no |

Harder run (scramble over 512 samples, a 32-word read every 200 clocks on each chip while writing = 190 MB/s, the fade's extra
read; display fault and late now have separate LED codes):

| period | 44 | 22 | 16 | 11 | 8 | 6 | 5 | 4 |
|---|---|---|---|---|---|---|---|---|
| writes kept up | yes | yes | yes | no | late already | late already | late already | late already |
| display fault | no | no | no | no | no | no | no | no |
| sample read back wrong | no | no | no | no | no | no | no | no |

- The byte masks work on this board: no wrong sample in either run.
- The display never faulted, even with writes saturating the chip.
- Write limit per chip under the harder load: between 16 and 11 clocks (9.3 to 13.5 M/s). The renderer needs 4.94 M samples in 0.37 s =
  13.4 M/s; rows alternate between chips, so raster order puts all of it on one chip (above the limit), and row pairs (row r and
  r+1 alternately per column) give each chip period 22: a margin of 1.4 to 2. Decision: masked single-sample writes, row pairs,
  no reorder buffer; the swap waits for every write accepted by the port plus the tail (as `m2_keyfill`'s `done`).

## Keyframe sequencer (`m2_seq`)

- Two keyframe buffers (hard cut): one shown, one rendered. The frame records' scale part depends only on the phase within a half-octave.
- Drift: level 0's keyframe is the same for every target (centred on -0.6). Keyframe l's centre is T(l) = T(0) r^l samples short of the
  target (r = 0.9475), and within a level the view's centre is T(l) h(p) samples from the keyframe's. h = 1 - 2^(-p/2) r^p (p 0..1), except at
  level 0, where it is zero for the first quarter of the level and joins that curve at its end. The braking stops at p = 0.063 at
  most, so a new target is taken where all targets show the same picture. The target keeps r^22 = 0.31 of its first offset.
- Phase table: 4096 records over the half-octave (one step is 0.0085 % in scale, 0.08 px at the screen edge), 144 bits wide. A phase
  accumulator with a fractional rate steps through it once per display frame.
- Rate: frames per half-octave = 2.25 x the last keyframe's render time + 2, at least 88, so the zoom slows where rendering is slow.
  If the next keyframe is not done at the end of the phase the picture holds there (safety net, not the normal path).
- Eased ends: the speed ramps linearly through zero, and braking starts early enough to stop at the end level (17/16 margin).
  Depth limit LMAX = 22 half-octave levels. A target change keeps the phase, so the scale does not jump.
- Keyframe pitch at level l: D0 / 2^(l/2), from two base values shifted; stop at about 2^11 units (2^-20), where rounding the
  pitch costs under a quarter pixel at the edge at the switch. Zoom back out by walking the levels down; a new target is taken at
  the widest level.
- The swap: renderer done (all samples accepted by the MCB, plus the tail) then, at the frame record change (y = 1081), new base and
  a one-clock flush for the reader; crossings by toggles.

### Sequencer on the board (2026-11-24, 37b679b's netlist)

The whole chip with 16 cores on the pixel clock: 6424 slices (40 %), 175/180 DSP, 52 RAMB16; all constraints met, worst clk0 slack 0.093 ns
(so any change there can break it). 8.4 to 9.1 W at the wall against 6.4 W for one core. In a 100 s camera recording the zoom runs
in and out and takes a new target; the one abrupt frame-to-frame step (7 times its neighbours) is the target change at the widest
view; the other steps are within 1.7 times theirs, no stretch is still, the LED stays green. The camera cannot show sub-pixel
shimmer or small keyframe-switch jumps. A spectrum of the step ratio has lines near 1.05 Hz (25 times the median in one 20 s
window; cause not established). In the smooth-count build's 120 s recording nothing stands out there: 4.1 times the median at 1.05 Hz,
5.0 at 0.92, the size expected of the largest of 600 noise bins (about 4, an estimate); he sees nothing on the panel.

### Eased zoom on the board (2026-11-24, 0445ada's netlist)

6593 slices (41 %), 175/180 DSP, 82 RAMB16; all constraints met. 240 s camera recording, zoom rate fitted by affine registration of
frames 0.5 s apart (472 of 479 fits with correlation above 0.9):

- cruise rate 0.68 octave/s, down to 0.39 octave/s where rendering is slow;
- turns, deep and wide: a linear ramp through zero, 0.50 to 0.53 octave/s2 at the seven sign changes that could be fitted;
- range of a dive 11.3 to 11.5 octaves (x2600 to x2850), eleven legs;
- LED green throughout, no still stretch. The four largest frame steps are target changes at the widest view (a hard cut);
  every other step is within 1.5 times its neighbours.

### Drift to the target on the board (2026-11-24, the netlist of 'the zero-speed test registered')

6629 slices (41 %), 175/180 DSP, 92 RAMB16; all constraints met. 420 s camera recording, 12593 frames: six wide turns through the same view
of the whole set, then dives to different targets. The largest frame step is 1.0 times its neighbours' median (the same metric gives
3 to 18 times at the four target changes of the earlier recording). Cruise 0.34 octave/s, 829 of 839 fits with correlation above 0.9; a round trip
takes 72.6 s.

### 128 targets and LMAX 32 on the board (2026-11-24, the netlist of 'target and drift tables read two registers deep')

6688 slices (42 %), 175/180 DSP, 112 RAMB16; all constraints met. 420 s camera recording, 12593 frames, four complete dives to four different
targets (the other 124 have not been seen on the panel). Largest frame step 1.0 times its neighbours' median. Cruise 0.34 octave/s; 821 of 839 fits
with correlation above 0.9, the 18 others at fine detail near the bottom of two dives. Each leg 16.4 to 16.6 octaves by integrating the fits
(16 nominal, plus the part level); 51.0 s a leg, 101.9 s a round trip, so the 128 targets take 3.6 h. LED green throughout.
The targets come from `scripts/m2_targets.py`; all 128 were measured at levels 1 to 32 in double precision on a 160x90 grid: share of grey
detail at most 0.19 (0.18 looks fine at full resolution, 0.29 is mush).

### What limits the depth (measured in software: 35-bit against double, 160x90 samples per target)

- Pitch in whole units of 2^-31: 1524 units at level 22. Its rounding sets LMAX; fraction bits in the coordinate adders would remove it.
- Rounding in the iteration changes fewer escape counts than a 0.1 px shift down to a pitch of about 48 units (level 32, 5 octaves deeper); at 12 units it
  changes as many. Deeper needs wider multipliers or perturbation.
- Render time at level 32: 0.1 to 0.85 s per keyframe at 2.4 G iterations/s.
- The target -0.7453+0.1127i is nearly featureless from level 34 (its coordinates have four digits).

## Smooth counts on the board (2026-11-24)

The renderer writes 16 n + `smooth.hex`[8 |z|²] (`scripts/m2_smooth.py`, 512 × 6 bits in LUTs, no DSP). In a floating-point model of that
arithmetic against a |z|² > 256 bailout (three targets, after removing the mean): std 0.08 to 0.09 counts, max 0.31, at levels 10 and 22; std 0.25
to 0.29, max 4.5, in the widest view. Largest |z|² at an escape there: 35.9 (the table covers 64). Cost over the whole-count build: 271 LUTs;
19,451 LUTs, 6,735 slices, 175 DSP48A1; all constraints met. On the panel the wide color areas show no steps (his eyes).
ISim does not re-evaluate `assign head = fmem[rp]` of a 49-bit memory when a write changes only some bits (slot right, wire stale), so the result
FIFO keeps |z|² in a separate 9-bit memory.

## Numbers from the fade study

Jump at the keyframe switch against a normal frame step at 1080p: 29 to 37 against 53 to 63 rms. Consult's fade-length table was checked only in its
5.5-frame row. The interior folding of 1/s² was rejected at a working count of 21 to 24 DSPs against 20 free.
