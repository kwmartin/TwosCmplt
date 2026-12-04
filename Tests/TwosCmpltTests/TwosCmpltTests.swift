// import Testing
// @testable import TwosCmplt

// @Test
// func testInit() async throws {
//     // Write your test here and use APIs like `#expect(...)` to check expected conditions.
//     let tc = TwoCmplt(value: 123)
//     #expect(tc.value == 123)
// }

import XCTest
import SharedTypes
import TwosCmplt

// filepath: Tests/TwosCmpltPackageTests/TwosCmpltPackageTests.swift
final class TwosCmpltPackageTests: XCTestCase {
    func testInit() {
        let tc = TwoCmplt(value: 123)
        XCTAssertEqual(tc.value,
         123)
    }

    // The cases below mirror test() in /home/Dropbox/programming/Python/CarrySave/lib/TwosCmpltLib.py,
    // so the two libraries are held to the same results.

    /// Change 1 (designer, 2026-12-04): default 16 bits unsigned; a negative value forces signed.
    func testConstructorDefaults() {
        let d = TwoCmplt(value: 127)
        XCTAssertEqual(d.nbits, 16)
        XCTAssertFalse(d.signed)
        let n = TwoCmplt(value: -5, nbits: 8, signed: false)
        XCTAssertTrue(n.signed)
        XCTAssertEqual(n.toInt(), -5)
    }

    private func chk(_ r: TwoCmplt, _ v: Int, _ n: Int, _ sgn: Bool, _ nm: String,
                     file: StaticString = #filePath, line: UInt = #line) {
        XCTAssertEqual(r.toInt(), v, "\(nm): value", file: file, line: line)
        XCTAssertEqual(r.nbits, n, "\(nm): nbits", file: file, line: line)
        XCTAssertEqual(r.signed, sgn, "\(nm): signed", file: file, line: line)
    }

    /// Change 2 (designer, 2026-12-04): a result is signed if either operand is signed;
    /// a negative Int operand counts as signed; unsigned with unsigned stays unsigned.
    func testSignedIfEither() {
        let s1 = TwoCmplt(value: 1, nbits: 8, signed: true)
        let u200 = TwoCmplt(value: 200, nbits: 8)
        chk(u200 + s1, -55, 8, true, "unsigned 200 + signed 1")
        chk(s1 + u200, -55, 8, true, "signed 1 + unsigned 200")
        chk(u200 - s1, -57, 8, true, "unsigned 200 - signed 1")
        chk(s1 - u200, 57, 8, true, "signed 1 - unsigned 200")
        chk(TwoCmplt(value: 3, nbits: 8) - TwoCmplt(value: 5, nbits: 8), 254, 8, false,
            "unsigned 3 - unsigned 5 wraps, stays unsigned")
        chk(u200 + (-1), -57, 8, true, "unsigned 200 + Int -1")
        chk(u200 + 1, 201, 8, false, "unsigned 200 + Int 1")
        chk(u200 - 1, 199, 8, false, "unsigned 200 - Int 1")
        var x = u200; x += s1
        chk(x, -55, 8, true, "unsigned += signed")
        x = u200; x -= s1
        chk(x, -57, 8, true, "unsigned -= signed")
        chk(u200 ^ s1, -55, 8, true, "unsigned ^ signed")
        chk(u200 & s1, 0, 8, true, "unsigned & signed")
        chk(u200 | s1, -55, 8, true, "unsigned | signed")
        chk(u200 & -1, -56, 8, true, "unsigned & Int -1")
        XCTAssertTrue(u200.joinBts(reg: s1).signed, "unsigned joinBts signed")
        let cs = TwoCmplt.csAdd(csin: [u200, s1, TwoCmplt(value: 0, nbits: 8)])
        XCTAssertTrue(cs.sum.signed && cs.crry.signed, "csAdd with a signed input")
        let u3 = TwoCmplt(value: 3, nbits: 4)
        XCTAssertTrue(TwoCmplt.concatSegs(segs: [.two(u3), .two(s1)]).signed, "concatSegs unsigned, signed")
        XCTAssertFalse(TwoCmplt.concatSegs(segs: [.two(u3), .two(u3)]).signed, "concatSegs unsigned, unsigned")
    }

    /// Change 3 (designer, 2026-12-04): multiply uses the signed values int(a)*int(b),
    /// signed if either operand is.
    func testMultiplySignedValues() {
        let m1 = TwoCmplt(value: -1, nbits: 4, signed: true)
        chk(m1 * m1, 1, 8, true, "-1 * -1 (4 bits)")
        let u200 = TwoCmplt(value: 200, nbits: 8)
        chk(u200 * TwoCmplt(value: -1, nbits: 8), -200, 16, true, "unsigned 200 * signed -1")
        chk(u200 * TwoCmplt(value: 3, nbits: 8), 600, 16, false, "unsigned 200 * unsigned 3")
        chk(u200 * -1, -200, 16, true, "unsigned 200 * Int -1")
        chk(u200 * 3, 600, 16, false, "unsigned 200 * Int 3")
        chk(TwoCmplt(value: -11, nbits: 8) * TwoCmplt(value: 16, nbits: 6, signed: true), -176, 14, true,
            "-11 * 16 (6 bits)")
        let s3 = TwoCmplt(value: -3, nbits: 8), s5 = TwoCmplt(value: -5, nbits: 8)
        chk(TwoCmplt.multN(lhs: s3, rhs: s5, rshift: 1), 8, 15, true,
            "multN(-3, -5, rshift 1), rounded: (15 + 1) >> 1; 8 + 8 - 1 bits (change 6)")
        Glbls.mltTruncate = true
        defer { Glbls.mltTruncate = false }
        chk(TwoCmplt(value: -64, nbits: 8) * TwoCmplt(value: 64, nbits: 8, signed: true), -16, 8, true,
            "truncating -64 * 64: (-4096) >> 8")
        // Fixed-point example of Sources/TwosCmpltTestingRunner/main.swift: 4.5 (0x48, exp 4) * 0.5
        // (0x80, exp 8) = 2.25 = 0x24 with exp 4. Multiply must not drop the exp fraction bits.
        let p = TwoCmplt(value: 0x48, nbits: 12, exp: 4, signed: true) * TwoCmplt(value: 0x80, nbits: 8, exp: 8)
        XCTAssertEqual(p.value, 0x24, "truncating 4.5 * 0.5")
    }

    private func flg(_ r: TwoCmplt, _ v: Int, _ ov: Bool, _ cy: Bool, _ nm: String,
                     file: StaticString = #filePath, line: UInt = #line) {
        XCTAssertEqual(r.toInt(), v, "\(nm): value", file: file, line: line)
        XCTAssertEqual(r.ovflw, ov, "\(nm): ovflw", file: file, line: line)
        XCTAssertEqual(r.crry, cy, "\(nm): crry", file: file, line: line)
    }

    /// Change 4 (designer, 2026-12-04): ovflw = the exact result does not fit; crry = carry out of
    /// the top bit (subtract: 1 = no borrow); zero computed; << never widens.
    func testFlags() {
        let s127 = TwoCmplt(value: 127, nbits: 8, signed: true), sm1 = TwoCmplt(value: -1, nbits: 8)
        flg(s127 + 1, -128, true, false, "signed 127 + 1")
        flg(sm1 + sm1, -2, false, true, "signed -1 + -1")
        let u255 = TwoCmplt(value: 255, nbits: 8)
        flg(u255 + 1, 0, true, true, "unsigned 255 + 1")
        XCTAssertTrue((u255 + 1).zero && !u255.zero, "zero flag")
        flg(TwoCmplt(value: 3, nbits: 8) - TwoCmplt(value: 5, nbits: 8), 254, true, false, "unsigned 3 - 5 (borrow)")
        flg(TwoCmplt(value: 5, nbits: 8) - TwoCmplt(value: 3, nbits: 8), 2, false, true, "unsigned 5 - 3 (no borrow)")
        let u200 = TwoCmplt(value: 200, nbits: 8), s1 = TwoCmplt(value: 1, nbits: 8, signed: true)
        flg(u200 + s1, -55, true, false, "unsigned 200 + signed 1 (201 does not fit signed 8 bits)")
        var xx = s127; xx += 1
        flg(xx, -128, true, false, "signed 127 += 1")
        let a = TwoCmplt(value: -11, nbits: 8)
        flg(a << 2, -44, false, false, "-11 << 2")
        flg(a << 4, 80, true, false, "-11 << 4 = -176 does not fit")
        flg(a << 10, 0, true, false, "-11 << 10: never widens")
        XCTAssertEqual((a << 10).nbits, 8, "<< keeps nbits")
        flg(u200 << 1, 144, true, false, "unsigned 200 << 1 = 400 does not fit")
        flg(-TwoCmplt(value: -128, nbits: 8), -128, true, false, "-(-128)")
        flg(u200 * 3, 600, false, false, "unsigned 200 * 3 (full width fits)")
    }

    /// Change 6 (designer, 2026-12-04): result width the wider operand's; multiply the sum, or with
    /// Glbls.mltTruncate the wider width keeping the top bits; multN na + nb - rshift, rounded.
    func testWidths() {
        chk(TwoCmplt(value: 15, nbits: 4) & TwoCmplt(value: 0x0F0, nbits: 12), 0, 12, false,
            "unsigned 4-bit & 12-bit is 12 bits")
        chk(TwoCmplt(value: -1, nbits: 4) & TwoCmplt(value: 0x0F0, nbits: 12, signed: true), 0x0F0, 12, true,
            "signed -1 (4 bits) sign-extends to 12 bits")
        chk(TwoCmplt.multN(lhs: TwoCmplt(value: -11, nbits: 8), rhs: TwoCmplt(value: 16, nbits: 6, signed: true),
            rshift: 6), -3, 8, true, "multN(-11, 16, 6): (-176 + 32) >> 6")
        chk(TwoCmplt.multN(lhs: TwoCmplt(value: -11, nbits: 8), rhs: TwoCmplt(value: 3, nbits: 8, signed: true),
            rshift: 2), -8, 14, true, "multN(-11, 3, 2), rounded: (-33 + 2) >> 2")
        chk(TwoCmplt(value: -7, nbits: 4) / TwoCmplt(value: 2, nbits: 8), -3, 8, true, "-7 / 2 is 8 bits")
        Glbls.mltTruncate = true
        defer { Glbls.mltTruncate = false }
        chk(TwoCmplt(value: -64, nbits: 8) * TwoCmplt(value: 64, nbits: 12, signed: true), -16, 12, true,
            "truncating 8-bit -64 * 12-bit 64: -4096 >> 8")
        chk(TwoCmplt(value: 1024, nbits: 12, signed: true) * TwoCmplt(value: 64, nbits: 8, signed: true), 256, 12, true,
            "truncating 1024 * 64: 65536 >> 8")
        Glbls.mltTruncate = false
        chk(TwoCmplt(value: -64, nbits: 8) * TwoCmplt(value: 64, nbits: 12, signed: true), -4096, 20, true,
            "full 8-bit * 12-bit is 20 bits")
    }

    /// Parity with Python (2026-12-04): /, %, saturating add, reductions, comparisons, Python-named
    /// methods. Same cases as test() in /home/Dropbox/programming/Python/CarrySave/lib/TwosCmpltLib.py.
    func testParity() {
        func s8(_ v: Int) -> TwoCmplt { TwoCmplt(value: v, nbits: 8, signed: true) }
        let u200 = TwoCmplt(value: 200, nbits: 8)
        chk(TwoCmplt(value: -7, nbits: 8) / s8(2), -3, 8, true, "-7 / 2 truncates toward 0")
        chk(TwoCmplt(value: -7, nbits: 8) % s8(2), -1, 8, true, "-7 % 2 has the sign of -7")
        chk(TwoCmplt(value: 7, nbits: 8) % s8(-2), 1, 8, true, "7 % -2")
        flg(u200 / TwoCmplt(value: 0, nbits: 8), 255, true, false, "unsigned 200 / 0 saturates to all ones")
        flg(s8(-5) / s8(0), -128, true, false, "-5 / 0 saturates to the most negative")
        flg(s8(5) / s8(0), 127, true, false, "5 / 0 saturates to the largest")
        flg(s8(-128) / s8(-1), -128, true, false, "-128 / -1 overflows")
        chk(u200 / 3, 66, 8, false, "unsigned 200 / Int 3")
        States.addMode = .saturate
        defer { States.addMode = .overflow }
        flg(s8(127) + 1, 127, true, false, "saturating 127 + 1")
        flg(s8(-128) - 1, -128, true, true, "saturating -128 - 1")
        flg(TwoCmplt(value: 255, nbits: 8) + 1, 255, true, true, "saturating unsigned 255 + 1")
        flg(TwoCmplt(value: 3, nbits: 8) - TwoCmplt(value: 5, nbits: 8), 0, true, false, "saturating unsigned 3 - 5")
        States.addMode = .overflow
        XCTAssertEqual([TwoCmplt(value: 0xFF, nbits: 8).andR(), TwoCmplt(value: 0xFE, nbits: 8).andR(),
                        TwoCmplt(value: 0, nbits: 8).orR(), TwoCmplt(value: 0b1011, nbits: 4).xorR()], [1, 0, 0, 1],
                       "reductions")
        XCTAssertEqual(&&TwoCmplt(value: 0xFF, nbits: 8), 1, "prefix && equals andR()")
        var x = TwoCmplt(value: -11, nbits: 8)
        XCTAssertEqual(x.selBit(n: 0), 1)
        XCTAssertEqual(x.selBits(n1: 7, n2: 4).value, 15)
        chk(x.setBit(0, n1: 0), -12, 8, true, "setBit(0, 0) of -11")
        chk(x.setBits(0b11, n1: 3, n2: 2), -4, 8, true, "setBits(3, 3, 2) of -12")
        var y = TwoCmplt(value: 0, nbits: 8)
        chk(y.set(300), 44, 8, false, "set(300) wraps to 8 bits")
        var z = TwoCmplt(value: -11, nbits: 8)
        chk(z.setNbits(12), -11, 12, true, "setNbits(12) sign-extends")
        chk(TwoCmplt(value: -11, nbits: 8).setNbits(nbits: 4), 5, 4, true, "setNbits(nbits: 4) keeps the low 4 bits")
        XCTAssertEqual(u200.toDbl(), 200.0, "toDbl unsigned")
        XCTAssertEqual(TwoCmplt(value: -11, nbits: 8).toDbl(), -11.0, "toDbl signed")
        XCTAssertEqual(TwoCmplt(value: -11, nbits: 8).hex(), "f5")
        XCTAssertEqual(TwoCmplt(value: -11, nbits: 8).bin(), "11110101")
        XCTAssertTrue(TwoCmplt(value: 5, nbits: 8) != TwoCmplt(value: 5, nbits: 12), "== needs equal widths")
        XCTAssertTrue(TwoCmplt(value: 5, nbits: 8) == s8(5) && TwoCmplt(value: 5, nbits: 8) == 5, "== value")
        XCTAssertTrue(TwoCmplt(value: 255, nbits: 8) != -1 && TwoCmplt(value: 255, nbits: 8) != s8(-1),
                      "unsigned 255 is not -1")
        XCTAssertTrue(u200 < 300 && u200 > -1 && s8(-1) < u200, "comparison with an Int")
        chk(3 - u200, 59, 8, false, "Int 3 - unsigned 200 wraps")
        chk(10 + u200, 210, 8, false, "Int 10 + unsigned 200")
        chk(2 * u200, 400, 16, false, "Int 2 * unsigned 200")
        flg(s8(-128).abs(), -128, true, false, "abs() method, same")
        chk(u200.sgnd(), -56, 8, true, "sgnd")
        chk(s8(-11).unsgnd(), 245, 8, false, "unsgnd")
        chk(s8(-11).resize(12), -11, 12, true, "resize(12)")
        chk(s8(-11).trunc(4), 5, 4, true, "trunc(4)")
        flg(TwoCmplt(value: 1, nbits: 8) << 70, 0, true, false, "1 << 70 overflows")
        chk(s8(-11) >> 70, -1, 8, true, "-11 >> 70")
        let q = [1, 2, 3, 4].map { TwoCmplt(value: $0, nbits: 8) }
        XCTAssertEqual(TwoCmplt.csAddN(csin: q).toInt(), 10, "csAddN")
        XCTAssertEqual(TwoCmplt.csAdd2Subt1(csin: [q[3], q[1], q[0]]).toInt(), 5, "csAdd2Subt1")
        XCTAssertEqual(TwoCmplt.csAdd3Subt1(csin: q).toInt(), 2, "csAdd3Subt1")
    }

    /// Floor division and concatSegs with Int segments (designer, 2026-12-04). Same cases as
    /// test() in /home/Dropbox/programming/Python/CarrySave/lib/TwosCmpltLib.py.
    func testFloorDivConcat() {
        func s8(_ v: Int) -> TwoCmplt { TwoCmplt(value: v, nbits: 8, signed: true) }
        chk(TwoCmplt(value: -7, nbits: 8).floorDiv(s8(2)), -4, 8, true, "-7 floorDiv 2 = -4 (/ gives -3)")
        chk(floorDiv(TwoCmplt(value: 7, nbits: 8), s8(-2)), -4, 8, true, "floorDiv(7, -2) = -4")
        chk(TwoCmplt(value: 7, nbits: 8).floorDiv(s8(2)), 3, 8, true, "7 floorDiv 2")
        chk(TwoCmplt(value: -8, nbits: 8).floorDiv(s8(2)), -4, 8, true, "-8 floorDiv 2 (exact)")
        chk(TwoCmplt(value: 200, nbits: 8).floorDiv(3), 66, 8, false, "unsigned 200 floorDiv Int 3")
        chk(TwoCmplt(value: -7, nbits: 4).floorDiv(TwoCmplt(value: 2, nbits: 8)), -4, 8, true,
            "-7 (4 bits) floorDiv 2 (8 bits) is 8 bits")
        flg(s8(-5).floorDiv(s8(0)), -128, true, false, "-5 floorDiv 0 saturates as /")
        flg(s8(-128).floorDiv(s8(-1)), -128, true, false, "-128 floorDiv -1 overflows")
        chk(TwoCmplt(value: -7, nbits: 8).floorMod(s8(2)), 1, 8, true, "-7 floorMod 2 = 1 (% gives -1)")
        chk(floorMod(TwoCmplt(value: 7, nbits: 8), s8(-2)), -1, 8, true, "floorMod(7, -2) = -1")
        chk(TwoCmplt(value: 200, nbits: 8).floorMod(3), 2, 8, false, "unsigned 200 floorMod Int 3")
        for (av, bv) in [(-7, 2), (7, -2), (-7, -2), (7, 2), (-128, 3)] {
            let q = s8(av).floorDiv(s8(bv)), r = s8(av).floorMod(s8(bv))
            XCTAssertEqual(q.toInt() * bv + r.toInt(), av, "(a floorDiv b) * b + floorMod(a, b) == a for \(av), \(bv)")
        }
        chk(TwoCmplt.concatSegs(segs: [.two(TwoCmplt(value: 3, nbits: 4)), .int(5)]), 0b0011101, 7, false,
            "concat 4-bit 3, Int 5 (3 bits)")
        chk(TwoCmplt.concatSegs(segs: [.two(TwoCmplt(value: 1, nbits: 2)), .int(-1)]), 3, 3, true,
            "concat 2-bit 1, Int -1 (1 bit): 011, signed")
        chk(TwoCmplt.concatSegs(segs: [.int(-3), .two(TwoCmplt(value: 0, nbits: 2))]), -12, 5, true,
            "concat Int -3 (3 bits 101), 2-bit 0: 10100")
        chk(TwoCmplt.concatSegs(segs: [.two(TwoCmplt(value: 1, nbits: 1)), .int(0)]), 2, 2, false,
            "concat 1-bit 1, Int 0 (one 0 bit)")
    }
}