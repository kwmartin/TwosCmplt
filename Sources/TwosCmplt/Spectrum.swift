// Spectrum figures of a complex tone, ported from CarrySave/models/ldi_resonator/ldi_reference_bbit.py measure(z, F0)
// (plan ~/.claude/plans/ldi-rsntr4-swift-model-2026-12-04.md step 6), and the FFT it needs.
import Foundation

extension LdiRsntr4 {

    /// measure(z, F0), z = zr + j zi: the tone frequency by a golden-section search (90 steps) of |sum e^(-j2pi f n) z|
    /// over F0 +- 2/N; the fitted tone a e^(j2pi Fm n) subtracted; P = |FFT(z - tone)/N|^2 with bin 0 and the bin
    /// (N - k0) mod N zeroed (k0 = round(Fm N)). Returns, formatted as Python does (dB re 1 output unit^2):
    /// tone (20 log10 |a|), tot (10 log10 sum P, the remainder), spur (10 log10 max P), sfdr (tone - spur),
    /// near (10 log10 max P within round(0.005 N) bins of k0).
    public static func measure(_ zr: [Double], _ zi: [Double], _ F0: Double) -> [String: String] {
        let N = zr.count
        let twoPi = 2 * Double.pi
        // |vdot(exp(2j pi f n), z)|; the angle is (2 pi f) n, as numpy evaluates 2j * np.pi * f * n
        func dot(_ f: Double) -> (Double, Double) {
            let w = twoPi * f
            var re = 0.0, im = 0.0
            for n in 0..<N {
                let t = w * Double(n), c = cos(t), s = sin(t)
                re += c * zr[n] + s * zi[n]          // conj(e) z
                im += c * zi[n] - s * zr[n]
            }
            return (re, im)
        }
        func amp(_ f: Double) -> Double { let (re, im) = dot(f); return (re * re + im * im).squareRoot() }
        var lo = F0 - 2 / Double(N), hi = F0 + 2 / Double(N)
        let g = (5.0.squareRoot() - 1) / 2
        for _ in 0..<90 {
            let m1 = hi - g * (hi - lo), m2 = lo + g * (hi - lo)
            if amp(m1) < amp(m2) { lo = m1 } else { hi = m2 }
        }
        let Fm = (lo + hi) / 2
        var (ar, ai) = dot(Fm); ar /= Double(N); ai /= Double(N)
        var xr = [Double](repeating: 0, count: N), xi = [Double](repeating: 0, count: N)
        let w = twoPi * Fm
        for n in 0..<N {
            let t = w * Double(n), c = cos(t), s = sin(t)
            xr[n] = zr[n] - (ar * c - ai * s)
            xi[n] = zi[n] - (ar * s + ai * c)
        }
        fftAnyN(&xr, &xi)
        var P = [Double](repeating: 0, count: N)
        let nn = Double(N) * Double(N)
        for k in 0..<N { P[k] = (xr[k] * xr[k] + xi[k] * xi[k]) / nn }
        let k0 = pyRound(Fm * Double(N))
        P[0] = 0; P[((N - k0) % N + N) % N] = 0
        let near = pyRound(0.005 * Double(N))
        var nearMax = 0.0
        for n in 0..<N {
            let d = min(((n - k0) % N + N) % N, ((k0 - n) % N + N) % N)
            if d <= near { nearMax = max(nearMax, P[n]) }
        }
        let db = { (x: Double) in 10 * log10(x) }
        let tone = 20 * log10((ar * ar + ai * ai).squareRoot()), spur = db(P.max()!)
        return ["tone": fmt("%.2f", tone), "tot": fmt("%.2f", db(P.reduce(0, +))), "spur": fmt("%.2f", spur),
                "sfdr": fmt("%.1f", tone - spur), "near": fmt("%.2f", db(nearMax)),
                "fm": fmt("%.17g", Fm)]       // fm: not in Python's dict (diagnostic: the fitted frequency)
    }

    /// In-place forward DFT of any length N (numpy's sign: X_k = sum x_n e^(-j2pi nk/N)) by Bluestein's algorithm:
    /// nk = (n^2 + k^2 - (k - n)^2)/2, so X_k = c_k sum_n (x_n c_n) conj(c_(k-n)), c_n = e^(-j pi n^2/N): a
    /// convolution, done with power-of-2 FFTs of length M >= 2N - 1. For N a power of 2 the radix-2 FFT directly.
    public static func fftAnyN(_ re: inout [Double], _ im: inout [Double]) {
        let N = re.count
        if N & (N - 1) == 0 { fft2(&re, &im, inverse: false); return }
        var M = 1
        while M < 2 * N - 1 { M <<= 1 }
        // chirp c_n = e^(-j pi n^2/N), the angle from n^2 mod 2N (exact integers)
        var cr = [Double](repeating: 0, count: N), ci = [Double](repeating: 0, count: N)
        for n in 0..<N {
            let t = Double.pi * Double((n * n) % (2 * N)) / Double(N)
            cr[n] = cos(t); ci[n] = -sin(t)
        }
        var ar = [Double](repeating: 0, count: M), ai = [Double](repeating: 0, count: M)
        for n in 0..<N {                       // a = x c
            ar[n] = re[n] * cr[n] - im[n] * ci[n]
            ai[n] = re[n] * ci[n] + im[n] * cr[n]
        }
        var br = [Double](repeating: 0, count: M), bi = [Double](repeating: 0, count: M)
        br[0] = cr[0]; bi[0] = -ci[0]
        for m in 1..<N {                       // b = conj(c), circular
            br[m] = cr[m]; bi[m] = -ci[m]
            br[M - m] = cr[m]; bi[M - m] = -ci[m]
        }
        fft2(&ar, &ai, inverse: false)
        fft2(&br, &bi, inverse: false)
        for k in 0..<M {
            let r = ar[k] * br[k] - ai[k] * bi[k], i = ar[k] * bi[k] + ai[k] * br[k]
            ar[k] = r; ai[k] = i
        }
        fft2(&ar, &ai, inverse: true)          // includes the 1/M
        for k in 0..<N {
            re[k] = cr[k] * ar[k] - ci[k] * ai[k]
            im[k] = cr[k] * ai[k] + ci[k] * ar[k]
        }
    }

    /// Iterative radix-2 FFT (length a power of 2); inverse: e^(+j...) and divided by the length.
    static func fft2(_ re: inout [Double], _ im: inout [Double], inverse: Bool) {
        let n = re.count
        var j = 0
        for i in 1..<n {                       // bit reversal
            var bit = n >> 1
            while j & bit != 0 { j ^= bit; bit >>= 1 }
            j |= bit
            if i < j { re.swapAt(i, j); im.swapAt(i, j) }
        }
        let sign = inverse ? 1.0 : -1.0
        // twiddles e^(sign j 2 pi k/n), k < n/2, computed directly (no recurrence error)
        var wr = [Double](repeating: 0, count: n / 2), wi = [Double](repeating: 0, count: n / 2)
        for k in 0..<n / 2 {
            let t = 2 * Double.pi * Double(k) / Double(n)
            wr[k] = cos(t); wi[k] = sign * sin(t)
        }
        var len = 2
        while len <= n {
            let half = len / 2, step = n / len
            var s = 0
            while s < n {
                for k in 0..<half {
                    let tr = wr[k * step], ti = wi[k * step]
                    let a = s + k, b = a + half
                    let xr = re[b] * tr - im[b] * ti, xi = re[b] * ti + im[b] * tr
                    re[b] = re[a] - xr; im[b] = im[a] - xi
                    re[a] += xr; im[a] += xi
                }
                s += len
            }
            len <<= 1
        }
        if inverse {
            let f = 1 / Double(n)
            for i in 0..<n { re[i] *= f; im[i] *= f }
        }
    }
}
