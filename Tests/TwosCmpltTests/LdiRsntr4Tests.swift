import XCTest
@testable import TwosCmplt

// The Swift port of CarrySave's LDI_RSNTR4 model (Sources/TwosCmplt/LdiRsntr4Model.swift; plan
// ~/.claude/plans/ldi-rsntr4-swift-model-2026-12-04.md). Expected values from Python (2026-12-04):
//  - bench: CarrySave/models/ldi_resonator/check_ldi_rsntr4.py 10, the first 4 (XR, XQ) of Struct and of v2g, with
//    the SimLib dsp/cmplx/ldi_rsntr4.yml bench: KCOEF 102902, CCOEF 523656, O0_ST 4194304, O1_ST 0, g = 4;
//  - p64: ldi_rsntr4_model.v2g(K4, C, 262082, 262144*16, 0, 4), K4 = round(2 sin(pi/64) 2^20) = 102902,
//    C = round(sqrt(1 - k^2/4) 2^19) = 523656 (k = K4/2^20): period 1000 and the last period (262081), 0 wraps.
// The model is self-contained; only testBenchRule reads SimLib and Resources/SimSpcs (skipped without SimLib).
final class LdiRsntr4Tests: XCTestCase {

    func testMult24IsFloorWithManyGuardBits() {
        var rng = SplitMix64(seed: 3)
        for _ in 0..<2000 {
            let K = Int(rng.next() % 34951) + 1, x = Int(rng.next() % (1 << 24)) - (1 << 23)
            XCTAssertEqual(LdiRsntr4.mult24(LdiRsntr4.table(K), x, 24) >> 24, (K * x) >> 20)
        }
    }

    func testV2gBenchStart() {
        let r = LdiRsntr4.v2g(102902, 523656, 4, LdiRsntr4.sx(4194304, 24), 0, 4)
        XCTAssertEqual(r.XR, [0, -205805, -615432, -1019132])
        XCTAssertEqual(r.XQ, [0, 4189248, 4148902, 4068601])
    }

    func testV2gP64() {
        XCTAssertEqual(LdiRsntr4.k4("p64"), 102902)
        XCTAssertEqual(LdiRsntr4.cOf(102902), 523656)
        let r = LdiRsntr4.v2g(102902, 523656, 262082, 262144 * 16, 0, 4)
        XCTAssertEqual(r.wraps, 0)
        XCTAssertEqual(r.XR[1000], 2815634); XCTAssertEqual(r.XQ[1000], -3108775)
        XCTAssertEqual(r.XR[262081], 183622); XCTAssertEqual(r.XQ[262081], 4190230)
    }

    func testSetTmplt() {
        XCTAssertEqual(LdiRsntr4.setTmplt("$a ${b}c $$d", ["a": "1", "b": "2"]), "1 2c $d")
    }

    func testFftMatchesDft() {
        let N = 60                                   // not a power of 2: Bluestein
        var re = (0..<N).map { sin(Double($0) * 0.7) + 0.1 * Double($0 % 7) }, im = (0..<N).map { cos(Double($0) * 1.3) }
        let r0 = re, i0 = im
        LdiRsntr4.fftAnyN(&re, &im)
        for k in 0..<N {
            var sr = 0.0, si = 0.0
            for n in 0..<N {
                let t = -2 * Double.pi * Double(n * k % N) / Double(N)
                sr += r0[n] * cos(t) - i0[n] * sin(t); si += r0[n] * sin(t) + i0[n] * cos(t)
            }
            XCTAssertEqual(re[k], sr, accuracy: 1e-9); XCTAssertEqual(im[k], si, accuracy: 1e-9)
        }
    }

    func testBenchRule() throws {
        try XCTSkipUnless(FileManager.default.fileExists(atPath: LdiRsntr4.simlib.path), "SimLib not on this machine")
        XCTAssertEqual(LdiRsntr4.checkBenchRule(), 0)
    }
}
