// TwosCmpltBench — per-operation timings for this library, mirroring the Julia library's
// bench/bench.jl (/home/Dropbox/programming/julia/TwosCmpltLib/bench/bench.jl): same
// operands, same operations, same names — for the speed comparison of 2026-12-09.
//
// Run (the release build is the fair side against Julia's JIT-compiled code):
//   swift build -c release --product TwosCmpltBench
//   .build/release/TwosCmpltBench
//
// Method: for each operation, 9 repeats of a tight loop of N calls; every result is
// consumed into a sink (printed at the end) so nothing is optimized away; the median
// repeat's ns/call is reported. The loop + closure + sink overhead (~1 ns, symmetric
// with the Julia side's closure call) is included, as in any tight-loop measurement.

import Foundation
import SharedTypes
import TwosCmplt

let A = TwoCmplt(value: 12345, nbits: 16, signed: true)
let B = TwoCmplt(value: -678, nbits: 16, signed: true)
let C = TwoCmplt(value: 255, nbits: 8)
let D = TwoCmplt(value: 1, nbits: 8)
let csAC: [TwoCmplt] = [C, C, C]   // constant: passed by copy-on-write, not rebuilt per call
nonisolated(unsafe) var sink = 0   // Int (= Int64 here); the DCE guard, printed at the end
// Operands pass through an opaque call so the optimizer cannot compute a constant operation once,
// outside the loop (it did once TwoCmplt became plain data, 2026-12-12); noop measures this call.
@_optimize(none) @inline(never) func ob<T>(_ x: T) -> T { x }

func benchTwoCmplt(_ name: String, _ iters: Int, _ f: () -> TwoCmplt) {
    var times = [Double]()
    var s = 0
    for _ in 0..<9 {
        let t0 = DispatchTime.now().uptimeNanoseconds
        for _ in 0..<iters { s = s &+ f().value }
        let t1 = DispatchTime.now().uptimeNanoseconds
        times.append(Double(t1 - t0) / Double(iters))
    }
    sink &+= s
    times.sort()
    print(String(format: "%-12@ %9.2f ns/op", name as NSString, times[times.count / 2]))
}

func benchScalar(_ name: String, _ iters: Int, _ f: () -> Int) {
    var times = [Double]()
    var s = 0
    for _ in 0..<9 {
        let t0 = DispatchTime.now().uptimeNanoseconds
        for _ in 0..<iters { s = s &+ f() }
        let t1 = DispatchTime.now().uptimeNanoseconds
        times.append(Double(t1 - t0) / Double(iters))
    }
    sink &+= s
    times.sort()
    print(String(format: "%-12@ %9.2f ns/op", name as NSString, times[times.count / 2]))
}

print("op             ns/op (Swift release, median of 9)")
benchTwoCmplt("noop",      10_000_000) { ob(A) }   // harness baseline: loop + closure + sink only
benchTwoCmplt("add",       10_000_000) { ob(A) + ob(B) }
benchTwoCmplt("sub",       10_000_000) { ob(A) - ob(B) }
benchTwoCmplt("mul",       10_000_000) { ob(A) * ob(B) }
benchTwoCmplt("multN r8",  10_000_000) { TwoCmplt.multN(lhs: ob(A), rhs: ob(B), rshift: 8) }
benchTwoCmplt("divq",      10_000_000) { ob(A) / ob(B) }
benchTwoCmplt("fdivq",     10_000_000) { ob(A).floorDiv(ob(B)) }
benchTwoCmplt("remq",      10_000_000) { ob(A) % ob(B) }
benchTwoCmplt("floormodq", 10_000_000) { ob(A).floorMod(ob(B)) }
benchTwoCmplt("and",       10_000_000) { ob(A) & ob(B) }
benchTwoCmplt("or",        10_000_000) { ob(A) | ob(B) }
benchTwoCmplt("xor",       10_000_000) { ob(A) ^ ob(B) }
benchTwoCmplt("shl",       10_000_000) { ob(A) << 3 }
benchTwoCmplt("shr",       10_000_000) { ob(A) >> 3 }
benchTwoCmplt("addI",      10_000_000) { ob(A) + 7 }
benchTwoCmplt("slct",      10_000_000) { ob(A).slctBts(15, 8) }
benchTwoCmplt("join",      10_000_000) { ob(C).joinBts(reg: ob(D)) }
benchTwoCmplt("csA3",       5_000_000) { TwoCmplt.csAdd(csin: ob(csAC)).sum }
benchTwoCmplt("csAddN x4",  2_000_000) { TwoCmplt.csAddN(csin: [ob(C), ob(C), ob(C), ob(C)]) }
benchTwoCmplt("sgnd",      10_000_000) { ob(A).sgnd() }
benchTwoCmplt("resize",    10_000_000) { ob(A).resize(24) }
benchTwoCmplt("trunc",     10_000_000) { ob(A).trunc(8) }
benchTwoCmplt("concat",     1_000_000) { TwoCmplt.concatSegs(segs: [.two(ob(C)), .two(ob(D)), .int(7)]) }
benchScalar("toDbl",       10_000_000) { Int(ob(A).toDbl().bitPattern) }
benchScalar("hex",          1_000_000) { ob(A).hex().utf8.count }
print("sink (DCE guard): \(sink)")