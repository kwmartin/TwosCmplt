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
    }
}