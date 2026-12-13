#!/usr/bin/env python3
"""ddfs_spectrum.py: output spectrum and SFDR of a DDFS run (Cordic3: Accum20, 36-bit accumulator, 20-bit phase).

Usage: ddfs_spectrum.py DATFILE FREQ PERIOD PNG [TITLE]
  DATFILE  lines "X Y" written by Cordic3 (one per sample, from the first accumulator update)
  FREQ     the accumulator increment (decimal or 0x hex); carrier = FREQ / 2^36 cycles per sample
  PERIOD   samples per exact (or near-exact) period; the FFT spans the largest whole number of periods
  PNG      figure to write

The FFT (rectangular window, coherent) is of X + jY; levels are dBc (relative to the carrier bin).
SFDR = carrier - largest other bin. Also reported: the SFDR of the ideal output with the same 20-bit
phase (round(2^20 cos), round(2^20 sin)), i.e. the phase-truncation limit, and the largest spur of the
CORDIC error alone (output - ideal). The plot is max-hold decimated so that every spur stays visible.
"""
import sys
import numpy as np
import matplotlib
matplotlib.use("Agg")
import matplotlib.pyplot as plt

dat, freq, per, png = sys.argv[1], int(sys.argv[2], 0), int(sys.argv[3]), sys.argv[4]
title = sys.argv[5] if len(sys.argv) > 5 else dat
d = np.loadtxt(dat, dtype=np.int64)
n = len(d) // per * per
z = d[:n, 0] + 1j * d[:n, 1]

k = np.arange(1, n + 1, dtype=np.uint64)                       # sample i holds the (i+1)-th accumulator value
ph = ((k * np.uint64(freq)) & np.uint64((1 << 36) - 1)) >> np.uint64(16)   # 20-bit phase (xaccum)
th = 2 * np.pi * ph.astype(np.float64) / 2**20
ideal = np.round(2**20 * np.cos(th)) + 1j * np.round(2**20 * np.sin(th))

def spectrum(v):
    return np.abs(np.fft.fft(v)) / n

A = spectrum(z)
kc = int(np.argmax(A))
dBc = 20 * np.log10(A / A[kc] + 1e-30)
others = np.delete(np.arange(n), kc)
ks = others[np.argmax(A[others])]
Ai = spectrum(ideal); kci = int(np.argmax(Ai))
sfdr, sfdr_ideal = -dBc[ks], 20 * np.log10(Ai[kci] / np.delete(Ai, kci).max())
err_spur = 20 * np.log10(spectrum(z - ideal).max() / A[kc])
e = z - ideal
f = np.fft.fftfreq(n)
print(f"{title}: n={n}, carrier f={f[kc]:.6f} ({freq / 2**36:.6f}), {20*np.log10(A[kc]/2**20):.2f} dBFS; "
      f"SFDR {sfdr:.1f} dB (spur at f={f[ks]:.6f}); ideal 20-bit-phase SFDR {sfdr_ideal:.1f} dB; "
      f"CORDIC error alone {err_spur:.1f} dBc; max|err| X {int(abs(e.real).max())} Y {int(abs(e.imag).max())}")

order = np.argsort(f); fs, ds = f[order], dBc[order]
blk = max(1, n // 4096)                                       # max-hold decimation to about 4096 points
m = len(fs) // blk * blk
fd = fs[:m].reshape(-1, blk)[np.arange(m // blk), ds[:m].reshape(-1, blk).argmax(1)]
dd = ds[:m].reshape(-1, blk).max(1)
fig, ax = plt.subplots(figsize=(10, 4.2), constrained_layout=True)
ax.vlines(fd, -170, dd, lw=0.7, color="#1f5fa8")
ax.axhline(-sfdr, color="#c03a2b", lw=0.8, ls="--", label=f"largest spur: SFDR {sfdr:.1f} dB")
ax.axhline(-sfdr_ideal, color="#555555", lw=0.8, ls=":", label=f"ideal with 20-bit phase: SFDR {sfdr_ideal:.1f} dB")
ax.set_ylim(-170, 5); ax.set_xlim(-0.5, 0.5)
ax.set_xlabel("frequency (cycles per sample)"); ax.set_ylabel("dBc")
ax.set_title(f"{title}: X + jY, {n} samples, carrier {freq / 2**36:.5f}; CORDIC error alone {err_spur:.1f} dBc")
ax.grid(alpha=0.3); ax.legend(loc="upper right", fontsize=8)
fig.savefig(png, dpi=110)
