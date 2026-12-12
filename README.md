<img width="50%" alt="G2_MandelbrotDz22" src="https://github.com/user-attachments/assets/802886e1-beeb-4840-98de-34a09320d327" />

# Pano Logic G2 Mandelbrot fly-through

Gateware that turns a **Pano Logic G2** thin client into a standalone wall panel. The
board boots from its own SPI flash, computes a continuous dive into the Mandelbrot set on the FPGA, and drives a
1920×1080 at 60 Hz display. No PC and no CPU are involved: the dive, the rendering, the resampling and the colouring
are all in logic.

The [Fujitsu Zero Client DZ22-2](https://github.com/skiphansen/panog2_dz22) shown above is also supported at DZ22-2's native resolution of 1680x1050.

## What it does

- **16 Mandelbrot cores** on hand-instantiated DSP48A1 multipliers (35-bit fixed point in two 18-bit limbs), one
  iteration per clock per core, 150 MHz.
- **Keyframes in DDR2.** The cores render a keyframe once per half zoom octave, larger than the screen (2964×1668,
  16-bit smooth escape count, 12.4 fixed). It is striped across both DDR2 chips (even lines on one, odd on the other).
  Every displayed frame is an **area-filtered downscale** of the current keyframe, so the zoom is smooth and the
  boundary detail is filtered, not aliased. The palette is applied per keyframe sample in linear light before
  averaging.
- **Sequencer.** It dives about 16 octaves into each of 128 precomputed targets, surfaces, and dives into the next.
  The zoom rate follows the renderer's progress, so the zoom slows where the iteration counts are high instead of
  stalling.
- **Output** through the board's CH7301C transmitters, on both the DVI port and the micro-HDMI port.

The design write-up, with the arithmetic, bandwidth and timing measurements and the choices not taken, is in
[`docs/m2-keyframes.md`](docs/m2-keyframes.md).

## Layout

| path | contents |
|---|---|
| `rtl/m2/` | the panel image: `m2_top.v` (`FULL = 1` is the fly-through, `FULL = 0` a static-keyframe test), renderer, sequencer, row reader, resampler, palette |
| `rtl/mandel/` | the iteration core (`mandel_core.v`, `mul35s.v`) and M1, an earlier block-RAM-only version (384×216, enlarged 5×) |
| `rtl/video/` | Chrontel CH7301 I2C init and DDR pads, clocks and timing (1080p60 by default), the board UCF (`pano_dvi.ucf`, plus `pano_dz22.ucf` for the DZ22-2) |
| `rtl/ddr/` | MIG 3.92 project for the two MT47H32M16 DDR2 chips, plus a DDR2 test and a throughput test |
| `rtl/blink/` | first light |
| `sim/` | ISim testbenches; most compare against vectors from the Python models (`gen_*.py`) |
| `scripts/` | build (`build_m2.sh`, `ise_build.sh`, `mig_gen.sh`), table generators and the Python model (`m2_*.py`), `bit2bin.py`, `pano_ldr.py` |
| `patches/` | changes to panog2_ldr (below) |

## Building

Spartan-6 has no open bitstream flow, so this needs **Xilinx ISE 14.7** (System Edition or a licence that covers
the LX100; the free WebPACK does not) with MIG 3.92 for the memory controllers, plus python3 with numpy.

```
scripts/build_m2.sh <outdir>
```

It generates the ROM tables, generates the MIG DDR2 controllers from `rtl/ddr/mig.prj`, and runs
xst/map/par/bitgen, leaving `m2_top.bit` and `m2_top.bin` in `<outdir>`. If python and ISE are on different machines,
run it with `STAGE=tables` on one and `STAGE=ise` on the other over a shared `<outdir>`. `ise_build.sh` targets `xc6slx100-2-fgg484`; set `PART=xc6slx150-2-fgg484` for a rev B board (not
tried).

For the **Fujitsu DZ22-2**, a 22" monitor with a rev B G2 inside (XC6SLX150), use

```
BOARD=dz22 scripts/build_m2.sh <outdir>
```

with an `<outdir>` of its own. The pins are the G2's; the build adds `rtl/video/pano_dz22.ucf` and the `PWR_STATUS`
sequence that wakes the LCD (as in Skip Hansen's
[DZ22-2 test](https://github.com/skiphansen/panologic-g2/tree/DZ22-2_test), which runs 1080p on both outputs), and
leaves unused pins without pulldowns. The LCD is on the G2's DVI port and the external DVI connector on its micro-HDMI
port. Both run at the LCD's native 1680×1050, with the timing its EDID asks for
([capture](https://github.com/skiphansen/panog2_dz22/blob/master/README.md#edid-info)): 146.25 MHz, 2240×1089 total,
hsync negative, vsync positive. The keyframes are the same as for 1080p; the LCD shows a smaller window of them. A split
build needs `BOARD=dz22` in both stages. The G2's status LED is not present.
Runs on a DZ22-2 (loaded over JTAG); all timing constraints met, worst pixel clock slack 0.317 ns.

The DDR2 controllers use **uncalibrated termination**: with MIG's calibrated termination one of the two chips read
back all zeros on this board, which fits a missing RZQ resistor.

## Loading it onto the board

Everything goes over Ethernet with **Skip Hansen's [panog2_ldr](https://github.com/skiphansen/panog2_ldr)**, so the
case never has to be opened. On a rev C board the image fits only the golden slot at 0x40000:

```
python3 scripts/pano_ldr.py <pano> cmd "tftp <server>"
python3 scripts/pano_ldr.py <pano> cmd "flash m2_top.bin 0x40000"
python3 scripts/pano_ldr.py <pano> cmd "verify"
python3 scripts/pano_ldr.py <pano> cmd "reboot 0x40000"
```

On a DZ22-2 or a rev B board (16 MB flash), use 0x900000, which is free in the stock layout, instead of 0x40000.

`pano_ldr.py dump` reads flash back to a file; back up the golden slot before the first flash.

`patches/` holds two changes to the loader:
- `panog2_ldr-lan.patch`: the loader no longer hangs on received frames longer than 592 bytes, and it no longer
  leaks a TCP connection per client-closed session, so it can sit on an ordinary LAN. This is merged upstream as
  [panog2_ldr PR 8](https://github.com/skiphansen/panog2_ldr/pull/8), and the prebuilt bitstreams there include it.
- `panog2_ldr-autoboot.patch`: `autoboot delayed` keeps the network up for 15 s after power-up and boots the
  application unless a command line arrives in that time. The panel then starts by itself, and it can still be
  reflashed remotely. Not upstream.

## Credits

- **Skip Hansen** ([skiphansen](https://github.com/skiphansen)): [panog2_ldr](https://github.com/skiphansen/panog2_ldr),
  the network loader every bitstream of this project was flashed with, and
  [pano_progfpga](https://github.com/skiphansen/pano_progfpga), which installs it on a factory Pano. Without them
  this would have meant soldering JTAG wires inside the case for every build.
- **Tom Verbeure** ([tomverbeure](https://github.com/tomverbeure)):
  [panologic-g2](https://github.com/tomverbeure/panologic-g2), the reverse engineering of the G2. The pinout in
  `rtl/video/pano_dvi.ucf` and the DDR2 pins come from his `Pano.ucf`, and his wiki explains the board.
- The rest of the Pano Logic hacking community, whose notes made a discarded thin client into a documented FPGA
  board.

Written with Claude Code.

## Licence

MIT, see [`LICENSE`](LICENSE). The patches in `patches/` apply to panog2_ldr and follow its terms.
