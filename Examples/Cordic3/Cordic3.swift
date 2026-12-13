/* Cordic3.swift: Cordic2b.swift with 3 extra fraction bits in Z, per-stage atan constants
 * and rounded butterfly shifts (butterFlyR). Cordic2b.swift is kept unchanged for comparison.
 *
 * Cordic2b.swift: an example of a high-level simulation using the TwoCmplt Library
 *
 * This example is a simulation of a DDFS based on using a CORDIC architecture to calculate
 * cosine and sine functions.
 *
 * The approach illustrates using structs for each block in the system
 * The structs are normally updated once per clock cycle
 *
 */


import TwosCmplt

import SharedTypes
import Foundation
import Glibc
import Yams
import ExamplesShared

public func MultPIovr4( xin: TwoCmplt ) -> TwoCmplt {
    var xout: TwoCmplt = TwoCmplt(0, nbits: 22)
    let val0 = xin.setNbits(nbits: 22)
    xout = TwoCmplt.csAddN(csin: [val0>>1, val0>>2, val0>>5, val0>>8, val0>>12])
    return xout
}

/**
 * An example of a second order oscillator with high frequency resolution. One use of this block
 * is for generating high quality on-chip test signals for D/A's. Note also that generating sine waves using
 * this approach has much less latency as compared to generating sine waves using DDFS's.
 *
 * - Parameter coeff: The coeff specifies the multiplication constant. It is a fraction between 0
 *   and 1. For a 16-bit signal path, the muliplication constant is taken coeff = K*65536 (i.e. 1<<16).
 *   The equation governing the frequency of oscillation is K = 2*sin(pi*f0) where f0 is a fraction; for
 *   example, if the oscillation period 16 clock cycles, take f0 = 1/16.
 *
 * - Parameter N: The number of periods to simulat for
 *
 * - Parameter accum: added to 24-bit TwoCmplt variable X2 each clock period. The carry-out of X2 is
*    added to coeff to give much greater resolution on the frequency of oscillation.
 */
func SimDDFS3 (freq: UInt, N: Int,
               path: String = "/home/Dropbox/programming/Swift/TwosCmplt/tools/Cordic3.dat") {

    let I18 = (1<<18)
    let I20 = (1<<20)
    let D18 = Double(I18)
    let D20 = Double(I20)
    let PI = Double.pi

    var accum: Accum20 = Accum20(freq: freq)
    var bttrFlys: [butterFlyR] = []

    var XlookUp: Mux = Mux(dataFile: "Xtable.dat")
    var YlookUp: Mux = Mux(dataFile: "Ytable.dat")

    // print(mux3.datVals)

    var msb_anal: MSB_anal = MSB_anal()
    var xaccum: TwoCmplt = TwoCmplt(0, nbits: 22, signed: false)
    var xpi_ovr4: TwoCmplt = TwoCmplt(0, nbits: 22, signed: false)
    var xaddr: TwoCmplt = TwoCmplt(0, nbits: 22, signed: false)

    // let scale = 0.6476382027663665
    // let scale = 0.894427191
    // let scale = 0.9993494242
    let nmbFLys = 14

    var X0 = TwoCmplt(0, nbits: 22, signed: true)
    var Y0 = TwoCmplt(0, nbits: 22, signed: true)
    var Z0 = TwoCmplt(0, nbits: 22, signed: true)

    var X1 = TwoCmplt(0, nbits: 22, signed: true)
    var Y1 = TwoCmplt(0, nbits: 22, signed: true)
    var Z1 = TwoCmplt(0, nbits: 22)

    var Xout: [Int] = Array(repeating: 0, count: N)
    var Yout: [Int] = Array(repeating: 0, count: N)
    var Xidl: Int
    var Yidl: Int
    var Xidls: [Int] = Array(repeating: 0, count: N)
    var Yidls: [Int] = Array(repeating: 0, count: N)
    var Xerrs: [Int] = Array(repeating: 0, count: N)
    var Yerrs: [Int] = Array(repeating: 0, count: N)

    // let F0: Double = 1.00/33.0
    // var cs: Double
    // var sn: Double

    // Z carries zBits extra fraction bits: one turn = 2^(20 + zBits) units. Stage k rotates by
    // atan(2^-k), so its constant is round(atan(2^-k) * 2^(20 + zBits) / (2*pi)), computed per stage.
    let zBits = 3
    let rotate_vals = (0..<nmbFLys).map { j -> Int in
        let k = Double(j + 5)
        return Int(round(atan(pow(2.0, -k)) * pow(2.0, Double(20 + zBits)) / (2 * PI)))
    }
    bttrFlys = (0..<nmbFLys).map { butterFlyR(rotate: (rotate_vals[$0]), index: ($0 + 5)) }

    _ = Y0

    // The next bit is just to test csAdd2Subt1() without having to do a whole new test bench
    let val0 = TwoCmplt(-13, nbits: 22, signed: true)
    let val1 = TwoCmplt(27, nbits: 22, signed: true)
    let val2 = TwoCmplt(-22, nbits: 22, signed: true)
    // let val3 = TwoCmplt(-32, nbits: 22, signed: true)
    let val4 = TwoCmplt.csAdd2Subt1(csin: [val0, val1, val2])
    print(val4, "(\(val4.toInt()))")

    for i in 0..<N {
        xaccum = (accum.update())
        xaccum.setNbits(22) // to be compatible with msb_anal, otherwise 2 MSB's are lost

        Xidl = Int(round(D20*cos(2*PI*Double(xaccum.toInt())/D20)))
        Yidl = Int(round(D20*sin(2*PI*Double(xaccum.toInt())/D20)))
        Xidls[i] = Xidl
        Yidls[i] = Yidl
        // cs = cos(Double(i)*2*Double.pi*F0)
        // sn = sin(Double(i)*2*Double.pi*F0)
        // print("i: \(i), cs: \(String(format: "%7.5f", cs)), sn: \(String(format: "%7.5f", sn))")

        xpi_ovr4 = msb_anal.update(accum: xaccum)   // xaccum is already 20 bits (Accum20)

        // Odd sector: X0 uses Ylookup and Y0 uses Xlookup (mirror about 45 degrees); MSB_anal has already
        // set rom_slct = 15 - slice, so the rotation is fine - 2^13 (negative, at most one slice).
        if msb_anal.bit0 == 1 {
            X0 =  YlookUp.selectDat(slct: msb_anal.rom_slct)
            Y0 =  XlookUp.selectDat(slct: msb_anal.rom_slct)
        } else {
            X0 =  XlookUp.selectDat(slct: msb_anal.rom_slct)
            Y0 =  YlookUp.selectDat(slct: msb_anal.rom_slct)
        }

        xaddr = xpi_ovr4
        Z0 = (xaddr & ((1<<13) - 1)) << zBits
        if msb_anal.bit0 == 1 { Z0 = Z0 - TwoCmplt(1<<(13 + zBits), nbits: 22, signed: true) }

        for k in 0..<nmbFLys {
            (X1, Y1, Z1) = bttrFlys[k].update(X: X0, Y: Y0, Z: Z0)
            // print("k: \(k), X1: \(X1.toInt()), Y1: \(Y1.toInt()), Z1: \(Z1.toInt())")
            (X0, Y0, Z0) = (X1, Y1, Z1)
        }

        if msb_anal.bit1 == 1 { swap( &X1, &Y1) }

        // print("i: \(i), X1: \(X1.toInt()), Y1: \( Y1.toInt()), Z1: \(Z1.toInt())")
        ()
        X1 = msb_anal.xinvert ? -X1 : X1
        Y1 = msb_anal.yinvert ? -Y1 : Y1

        // print("i: \(i), X1: \(X1.toInt()), Y1: \( Y1.toInt()))")

        Xout[i] = X1.toInt()
        Yout[i] = Y1.toInt()
        Xerrs[i] = Xout[i] - Xidls[i]
        Yerrs[i] = Yout[i] - Yidls[i]
        ()
    }

    //
    withFile(path, mode: "w") { fp in
        for i in 0..<N {
            // Write the string and add a newline
            let line = "\(String(format: "%d", Xout[i])) \(String(format: "%d", Yout[i]))\n"
            fputs(line, fp)
        }
    }
    ()
}

@main
struct RunCordic3 {
    static func main() {
        // Set freq = (1<<36)/Per, N = 2049*Per, and delete first T lines of output file
        // Optional arguments: Cordic3 FREQ N [PATH]; FREQ in decimal or 0x hex. No arguments: the defaults below.
        let args = CommandLine.arguments
        var freq: UInt = 0x75075075
        var N = 71715
        var path = "/home/Dropbox/programming/Swift/TwosCmplt/tools/Cordic3.dat"
        if args.count >= 3 {
            let f = args[1]
            freq = f.hasPrefix("0x") ? UInt(f.dropFirst(2), radix: 16)! : UInt(f)!
            N = Int(args[2])!
            if args.count >= 4 { path = args[3] }
        }
        let clock = ContinuousClock()
        let elapsed = clock.measure {
            SimDDFS3 (freq: freq, N: N, path: path)
        }
        print("Elapsed Time: \(elapsed)")

        let seconds = Double(elapsed.components.seconds) + Double(elapsed.components.attoseconds) / 1e18
        print("Time: ", String(format: "%.4f", seconds)) // prints 4 digits after decimal
        ()
    }
}
