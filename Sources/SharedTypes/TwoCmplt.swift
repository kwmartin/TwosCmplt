// Sources/Shared/TwosCmplt.swift

/**
 * @file  TwosCmplt.swift
 * A library for using Two's Complement Arithmetic Using a Swift struct.
 *
 * This file contains the TwoCmplt struct that includes most properties
 * for implementing two's complement arithmetic.
 *
 * @author  Kenneth Martin
 * @date    2025-10-21
 * @version 0.1
 */

import Foundation

@inlinable
public func msk_(_ n: Int) -> Int {
    (1 << n) - 1
}

/** 
 * struct TwoCmplt
 * Contains a two's complement integer.
 * - Parameter value: The exact bits for the integer; might be less than nbits.
 * - Parameter nbits: The number of bits used for the two's complement integer.
 * - Parameter exp: The number of lsbs having weightings less than 1
 * - Parameter signed: true if integer is signed.
 * - Parameter ovflw: true if an ovflw occured.
 * - Parameter crry: true if the operation generated an output crry
 */
public struct TwoCmplt: CustomStringConvertible, Equatable {
    nonisolated(unsafe) public static var glblStates: States?
    public var value: Int = 0  // always the two's complement value
    public var nbits: Int = 16 // should always be set
    public var exp: Int = 0 // often defaults to 0
    public var signed: Bool = false // effects carry extension
    public var ovflw: Bool = false // not necessarily cleared; for now clear if using
    public var crry: Bool = false // not usually set to 0 when no crry

    /**
     * initialize two's complement variable setting the value using value:.
     *
     * - Parameter value: the initial value, can be specified in decimal, hex, binary, etc.
     * - Parameter nbits: the size of the two's complement integer
     * - Parameter exp: the precision of the interger, defaults to 0
     * - Parameter signed: defaults to false or unsigned
     * - Returns string: currently in hex format including leading 0's.
     */
    public init(value: Int, nbits: Int = 16, exp: Int = 0, signed: Bool = false) {
        /*
            value is always nbits long or less and is the two's complement value
            when value is less than zero, it's msb is a '1' and it is exactly n-bits long
            when value is unsigned or signed and positive, it
            might be less than nbits long
        */
        self.signed = signed
        if value < 0 {
           self.value = ((1 << nbits) + value)&((1<<nbits)-1)
           self.signed = true
        } else {
            self.value = value&((1<<nbits)-1)
        }

        self.nbits = nbits
        self.ovflw = false
        self.crry = false

        self.exp = exp  // change 5: States.precMode removed; exp is whatever is given (0 for now)
    }

    /**
     * Initialize two's complement variable by specifying a Double, which is normally rounded
     * to an Int
     *
     * - Parameter value: the initial value, allows to be specified using double rounded to int
     * - Parameter nbits: the size of the two's complement integer
     * - Parameter exp: the precision of the interger, defaults to 0
     * - Parameter signed: defaults to false or unsigned
     * - Parameter rnd: if set to false uses truncation, default is true
     * - Returns string: currently in hex format including leading 0's.
     */
    public init(value: Double, nbits: Int = 16, exp: Int = 0, signed: Bool = false, rnd: Bool = true) {
        let val1 = value * Double(1<<exp)
        let var1 = (rnd == true) ? Int(val1.rounded()) : Int(val1)

        self.signed = signed
        if var1 < 0 {
           self.value = ((1<<nbits) + var1)&((1<<nbits)-1)
           self.signed = true
        } else {
            self.value = var1&((1<<nbits)-1)
        }

        self.nbits = nbits
        self.ovflw = false
        self.crry = false
        self.exp = exp  // change 5: States.precMode removed; exp is whatever is given (0 for now)
    }

    /**
     * Initialize two's complement variable with the first argument being an Int without a label.
     *
     * - Parameter value: allows for specifying value without label
     * - Parameter nbits: is still needed unless default of 16 is okay, specified using a label
     * - Parameter exp: the number of LSB cosidered to have weighting less than 1
     * - Parameter signed: true if TwoCmplt.value is considered negative whein it MSB is 1
     */
    public init(_ value: Int, nbits: Int = 16, exp: Int = 0, signed: Bool = false) {
        self.init(value: value, nbits: nbits, exp: exp, signed: signed)
    }

    /**
     * @fn description
     * description of two's complement variable.
     *
     * - Parameter none:.
     * - Returns string: currently in hex format including leading 0's.
     */
    public var description: String {
        let hex = String(self.value, radix: 16)
        let width = self.nbits
        let newHex = String(repeating: "0", count: ((width + 3)/4 - hex.count)) + hex
        let strng = "value: 0x\(newHex), nbits: \(self.nbits), exp: \(self.exp), signed: \(self.signed)"
        return strng
    }

    /**
     * display two's complement variable with binary representation and leading 0's.
     *
     * It does not take any parameters
     *
     * - Returns String:
     */
    public func display() -> String {
        let bnry = String(self.value, radix: 2)
        let width = self.nbits
        let newBnry = String(repeating: "0", count: (width - bnry.count)) + bnry
        let strng = "value: 0b\(newBnry), nbits: \(self.nbits), exp: \(self.exp), signed: \(self.signed)"
        return strng
    }

    /**
     * Multiply a two's complement integers and then rshifts by the nbits
     * specified by rshift. This is a convenience function for not requiring
     * Glbls.mltTruncate = true and then back to Glbls.mltTruncate = false.
     *
     * - Parameter lhs: a TwoCmplt value
     * - Parameter rhs: a TwoCmplt value
     * - Parameter rshift: the number of bits to shift by
     *
     * - Returns: new TwoCmplt value
     */
    public static func multN(lhs: TwoCmplt, rhs: TwoCmplt, rshift: Int) -> TwoCmplt {
        // Change 6 (designer, 2026-12-04): width lhs.nbits + rhs.nbits - rshift (was lhs.nbits), as
        // Python; rounds when States.roundMode == .round and rshift > 0 (1 << -1 traps).
        let nbits = lhs.nbits + rhs.nbits - rshift
        let exp = lhs.exp
        let signed = lhs.signed || rhs.signed  // rule 2
        var val = lhs.sval * rhs.sval // change 3: signed values, not bit patterns
        val = (States.roundMode == .round && rshift > 0) ? val + (1<<(rshift - 1)) : val
        val = val >> rshift // This extends sign if negative
        var ocmplt = TwoCmplt(value: val & ((1 << nbits) - 1), nbits: nbits, exp: exp, signed: signed)
        ocmplt.ovflw = !fits(val, nbits: nbits, signed: signed)  // change 4
        return ocmplt
    }

    /**
     * The integer the bit pattern stands for, ignoring exp: value, minus 2^nbits when signed and
     * the msb is 1 (Python's int(x)). Used by * and multN (change 3, 2026-12-04), where toInt()
     * would drop exp fraction bits.
     */
    /// Change 4 (designer, 2026-12-04): true when the nbits-bit value is 0; computed, so never stale.
    public var zero: Bool { (value & ((1 << nbits) - 1)) == 0 }

    /// Change 4: whether the integer x can be held in nbits with the given signedness.
    public static func fits(_ x: Int, nbits: Int, signed: Bool) -> Bool {
        return signed ? (x >= -(1 << (nbits - 1)) && x < (1 << (nbits - 1))) : (x >= 0 && x < (1 << nbits))
    }

    /// The representable value nearest to x (for saturating arithmetic).
    public static func clamp(_ x: Int, nbits: Int, signed: Bool) -> Int {
        let lo = signed ? -(1 << (nbits - 1)) : 0
        let hi = signed ? (1 << (nbits - 1)) - 1 : (1 << nbits) - 1
        return Swift.min(Swift.max(x, lo), hi)
    }

    public var sval: Int {
        let msb = 1 << (nbits - 1)
        return (signed && (value & msb) != 0) ? value - (msb << 1) : value
    }

    /// Floor division (designer, 2026-12-04; Python's //): the integer quotient rounded toward
    /// minus infinity; the wider width; signed if either is. Divide by 0 saturates as / does
    /// (signed: largest if self > 0, else most negative; unsigned: all ones) and sets ovflw.
    public func floorDiv(_ rhs: TwoCmplt) -> TwoCmplt {
        let a = sval, b = rhs.sval
        let n = Swift.max(nbits, rhs.nbits)
        let sgn = signed || rhs.signed
        let q: Int
        if b == 0 {
            q = sgn ? (a > 0 ? (1 << (n - 1)) - 1 : -(1 << (n - 1))) : (1 << n) - 1
        } else {
            let t = a / b
            q = (a % b != 0 && ((a < 0) != (b < 0))) ? t - 1 : t
        }
        var ocmplt = TwoCmplt(value: q & ((1 << n) - 1), nbits: n, exp: exp, signed: sgn)
        ocmplt.ovflw = b == 0 || !TwoCmplt.fits(q, nbits: n, signed: sgn)
        return ocmplt
    }

    /// Remainder with the sign of the divisor, a - b * floor(a / b) (designer, 2026-12-04; Python's
    /// % on ints), so (a.floorDiv(b)) * b + a.floorMod(b) == a; the wider width, signed if either is.
    /// % keeps the sign of the dividend and pairs with /. floorMod 0 is a precondition failure.
    public func floorMod(_ rhs: TwoCmplt) -> TwoCmplt {
        let a = sval, b = rhs.sval
        precondition(b != 0, "TwoCmplt floorMod 0")
        let n = Swift.max(nbits, rhs.nbits)
        let r0 = a % b
        let r = (r0 != 0 && ((r0 < 0) != (b < 0))) ? r0 + b : r0
        return TwoCmplt(value: r & ((1 << n) - 1), nbits: n, exp: exp, signed: signed || rhs.signed)
    }

    public func floorMod(_ rhs: Int) -> TwoCmplt {
        floorMod(TwoCmplt(value: rhs, nbits: nbits, signed: signed))
    }

    /// floorDiv by an Int: the Int becomes a TwoCmplt of self's width and signedness (as /)
    public func floorDiv(_ rhs: Int) -> TwoCmplt {
        floorDiv(TwoCmplt(value: rhs, nbits: nbits, signed: signed))
    }

    // Reductions (as the prefix operators &&, |, ^ in TwosCmplt): 1 or 0
    public func andR() -> Int { (value & ((1 << nbits) - 1)) == (1 << nbits) - 1 ? 1 : 0 }
    public func orR() -> Int { (value & ((1 << nbits) - 1)) != 0 ? 1 : 0 }
    public func xorR() -> Int { (value & ((1 << nbits) - 1)).nonzeroBitCount & 1 }

    // Python-named methods (2026-12-04), same behaviour as in
    // /home/Dropbox/programming/Python/CarrySave/lib/TwosCmpltLib.py
    public func sgnd() -> TwoCmplt { TwoCmplt(value: value, nbits: nbits, exp: exp, signed: true) }
    public func unsgnd() -> TwoCmplt { TwoCmplt(value: value, nbits: nbits, exp: exp, signed: false) }
    /// Bits n1..n2 as an (n1-n2+1)-bit value, unsigned unless signed is true
    public func slctBts(_ n1: Int, _ n2: Int, signed: Bool = false) -> TwoCmplt {
        precondition(n1 >= n2, "first arg \(n1) must be >= second arg \(n2)")
        let sz = n1 - n2 + 1
        return TwoCmplt(value: (value >> n2) & ((1 << sz) - 1), nbits: sz, signed: signed)
    }
    /// The same value in n bits (sign-extended, or wrapped when narrower); a new TwoCmplt
    public func resize(_ n: Int) -> TwoCmplt {
        TwoCmplt(value: sval & ((1 << n) - 1), nbits: n, exp: exp, signed: signed)
    }
    /// The low n bits, same signedness
    public func trunc(_ n: Int) -> TwoCmplt {
        TwoCmplt(value: value & ((1 << n) - 1), nbits: n, exp: exp, signed: signed)
    }
    /// The bit pattern padded to nbits (as bin())
    public func bts() -> String { bin() }

    /**
     * Converts the TwoCmplt to it's Int equivalent.
     * If the TwoCmplt is signed with it's msb a 1, it returns a negative Int
     *
     * - Returns: the TwoCmplt value as an Int discarding bits when self.exp > 0
     */
    public func toInt() -> Int {
        let x = self.value
        let n = self.nbits
        let val: Int
#if TWOSCMPLT_EXP_ALIGN
        // Note (2026-12-12): >> binds tighter than -, so only the sign term is shifted here; wrong for a
        // negative signed value when exp > 0. Unused while every exp is 0; fix before using exponents.
        val = self.signed ? (x&((1<<(n-1))-1)) - (x&(1<<(n-1))) >> self.exp : x >> self.exp
#else
        assert(self.exp == 0, "exp \(self.exp) != 0: build with TWOSCMPLT_EXP_ALIGN defined")
        val = self.signed ? (x&((1<<(n-1))-1)) - (x&(1<<(n-1))) : x
#endif
        return val
    }

    /**
     * Converts the TwoCmplt to it's Double equivalent.
     * If the TwoCmplt is signed with it's msb a 1, it returns a negative Double
     *
     * - Returns: the TwoCmplt value as an Double with exp bits forming fractional part
     */
    public func toDbl() -> Double {
        // 2026-12-04: sval, so an unsigned value is not read as signed (8-bit unsigned 200 gave -56)
        let val1 = Double(self.sval)
        let val2 = val1/pow(2.0, Double(self.exp))
        return val2
    }

    /**
     * Selects single bit from a TwoCmplt.
     *
     * - Parameter n: the bit position
     *
     * - Returns:  Int
     */
    public func selBit(n: Int) -> Int {
        let bt = (self.value >> n)&1
        return bt
    }

    /**
     * Selects bits from a TwoCmplt, the selected bits are always unsigned.
     *
     * - Parameter n1: the bit position of the msb
     * - Parameter n2: the bit position of the lsb
     *
     * - Returns:  TwoCmplt, unsigned and exp=0
     */
    public func selBits(n1: Int, n2: Int) -> TwoCmplt {
        assert(n1 >= n2) // for example selecting 1 bit from right, n1 = 1, n2 = 1
        let sz = n1 - n2 + 1
        let msk = (1<<sz) - 1
        let bts = (self.value >> n2)&msk
        let rtrn = TwoCmplt(value: bts, nbits: sz)
        return rtrn
    }

    /**
     * Sets bit of a TwoCmplt.
     *
     * - Parameter n1: the position of the bit to be set
     *
     * - Returns:  TwoCmplt, unsigned and exp=0
     */
    @discardableResult
    public mutating func setBit(_ val: Int, n1: Int) -> TwoCmplt {
        let msk = 1
        let bt = val&msk
        // 2026-12-04: on the bit pattern, masked (toInt() could store a negative value)
        self.value = ((self.value & ~(msk<<n1)) | (bt<<n1)) & ((1 << self.nbits) - 1)
        return self
    }

    /**
     * Sets bits of a TwoCmplt, the set bits are always unsigned.
     *
     * - Parameter n1: the bit position of the msb
     * - Parameter n2: the bit position of the lsb
     *
     * - Returns:  TwoCmplt, unsigned and exp=0
     */
    @discardableResult
    public mutating func setBits(_ val: Int, n1: Int, n2: Int) -> TwoCmplt {
        assert(n1 >= n2) // for example selecting 1 bit from right, n1 = 1, n2 = 1
        let sz = n1 - n2 + 1
        let msk = msk_(sz)
        let bts = val&msk
        // 2026-12-04: on the bit pattern, masked (toInt() could store a negative value)
        self.value = ((self.value & ~(msk<<n2)) | (bts<<n2)) & ((1 << self.nbits) - 1)
        return self
    }

    /**
     * Gets all the bits of a TwoCmplt.
     * The returned bits are unsigned and have exp=0.
     *
     * - Returns:  TwoCmplt always unsigned and exp=0
     */
    public func getBts() -> TwoCmplt {
        let ocmplt = TwoCmplt(value: self.value, nbits: self.nbits, exp: 0, signed: false)
        return ocmplt
    }

    /**
     * change the exp of self
     * The returned bits are unsigned and have exp=0
     *
     * - Parameter exp: The new precision
     *
     * - Returns TwoCmplt: Note: it can be ignored.
     */
    @discardableResult
    public mutating func setExp(exp: Int) -> TwoCmplt {
        self.exp = exp
        let ocmplt = TwoCmplt(value: self.value, nbits: self.nbits, exp: exp, signed: self.signed)
        return ocmplt
    }

    /**
     * set TwoCmplt to Int value
     *
     * - Parameter value: The value to set
     *
     * - Returns TwoCmplt: Note: it can be ignored.
     */
    @discardableResult
    public mutating func set(_ value: Int) -> TwoCmplt {
        let nbits = self.nbits
        if (value < 0) && (self.signed == true) {
           self.value = ((1 << nbits) + value)&((1<<nbits)-1)
        } else {
            self.value = value&((1<<nbits)-1)
        }
        return self
    }

    /**
     * change the nbits of self
     *
     * - Parameter nbits: The new number of bits. If signed and negative, sign bit is extended
     *
     * - Returns TwoCmplt: Note: it can be ignored.
     */
    @discardableResult
    public mutating func setNbits(_ nbits: Int) -> TwoCmplt {
        let val = self.toInt()
        let newCmplt: TwoCmplt = TwoCmplt(value: val, nbits: nbits, exp: self.exp, signed: self.signed)
        self = newCmplt
        return newCmplt
    }

    /**
     * concatanate bits to self
     *
     * - Parameter reg: is joined to the right of self
     *   before doing the concatanation, the bits of self are shifted to
     *   to give room
     * 
     *   The returned signed value is the same as reg.signed
     *
     * - Returns TwoCmplt: with nbits large enough to hold both sets of bits
     */
    public func joinBts(reg: TwoCmplt) -> TwoCmplt {
        let val1 = self.value<<reg.nbits
        let val2 = val1 | reg.value
        let nbits = self.nbits + reg.nbits
        let ocmplt = TwoCmplt(value: val2, nbits: nbits, exp: 0, signed: self.signed || reg.signed)  // rule 2
        return ocmplt
    }

    /**
     * concatanates a list of TwoCmplt's or Int's into a single TwoCmplt
     *
     * - Parameter segs: A list of [MixedValue] enums
     *
     * - Returns TwoCmplt: which is concatentation of all values in the list
     */
    public static func concatSegs(segs: [MixedValue]) -> TwoCmplt {
        /*
        Note: the result is signed if any segment is (rule 2, designer 2026-12-04; a negative
        Int segment counts as signed), with exp = 0. Was: always unsigned.
        Segments are concatanated in the order they appear in the array.
        */
        var ocmplt: TwoCmplt = TwoCmplt(value: 0, nbits:0)
        var anySigned = false
        for seg in segs {
            switch seg {
            case .int(let intNmb):
                anySigned = anySigned || intNmb < 0
                // 2026-12-04, as Python _intSegBits: n >= 0: its bit length, at least 1 (0 was
                // 0 bits and vanished); n < 0: the fewest two's-complement bits (was 64)
                let segn = intNmb >= 0 ? Swift.max(intNmb.bitWidth - intNmb.leadingZeroBitCount, 1)
                                       : (~intNmb).bitWidth - (~intNmb).leadingZeroBitCount + 1
                ocmplt.value = (ocmplt.value << segn) | intNmb&((1<<segn) - 1)
                ocmplt.nbits = ocmplt.nbits + segn
            case .two(let twoVal):
                anySigned = anySigned || twoVal.signed
                ocmplt.value = (ocmplt.value << twoVal.nbits) | twoVal.value
                ocmplt.nbits = ocmplt.nbits + twoVal.nbits
            }
        }
        ocmplt.signed = anySigned
        ocmplt.exp = 0
        return ocmplt
    }

    /**
     * Absolute value of self.value.
     *
     * - Returns:  TwoCmplt were value is always positive
     */
    public func abs() -> TwoCmplt {
        // 2026-12-04, as abs(_:) and Python: keeps nbits, exp and signedness (was: unsigned, exp 0);
        // ovflw when |value| does not fit (abs(-128) in 8 bits)
        let val = Swift.abs(self.sval)
        var ocmplt = TwoCmplt(value: val & ((1 << nbits) - 1), nbits: nbits, exp: exp, signed: signed)
        ocmplt.ovflw = !TwoCmplt.fits(val, nbits: nbits, signed: signed)
        return ocmplt
    }


    /**
     * Returns the String representation of the TwoCmplt value using binary notation.
     *
     * - Returns:  String in binary format; note no leading "0b"
     */
    public func bin() -> String {
        let bnry = String(self.value, radix: 2)
        let width = self.nbits
        let binaryString = String(repeating: "0", count: (width - bnry.count)) + bnry
        return binaryString
    }

    /**
     * Returns the String representation of the TwoCmplt value using hex notation.
     *
     * - Returns:  String in hex format; note no leading "0x"
     */
    // public mutating func hex() -> String {
    public func hex() -> String {
        let hex = String(self.value, radix: 16)
        let width = self.nbits
        let hexString = String(repeating: "0", count: ((width + 3)/4 - hex.count)) + hex
        // self.repr = hexString
        return hexString
    }

}
