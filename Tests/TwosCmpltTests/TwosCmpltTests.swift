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
}