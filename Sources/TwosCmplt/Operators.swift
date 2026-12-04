// In TwosCmplt/Operators.swift
import SharedTypes


infix operator >> : BitwiseShiftPrecedence
infix operator << : BitwiseShiftPrecedence
infix operator * : MultiplicationPrecedence
infix operator + : AdditionPrecedence
infix operator - : AdditionPrecedence
infix operator == : ComparisonPrecedence
infix operator < : ComparisonPrecedence
infix operator > : ComparisonPrecedence
infix operator <= : ComparisonPrecedence
infix operator >= : ComparisonPrecedence
infix operator && : LogicalConjunctionPrecedence
infix operator || : LogicalConjunctionPrecedence
infix operator += : AssignmentPrecedence
infix operator -= : AssignmentPrecedence

prefix operator &&
prefix operator |
prefix operator ^
prefix operator -

// extension TwoCmplt: Comparable {

/**
 * Check if lhs is equal to rhs after aligning both arguments to 
 * have the same precision. The arguments can have different nbits
 * and still return true as long as the values are the same.
 *
 * - Parameter lhs: TwoCmplt argument.
 * - Parameter rhs: The other TwoCmplt argument.
 *
 * - Returns: Return true if both have the same value, else return false.
 */
public func == (lhs: TwoCmplt, rhs: TwoCmplt) -> Bool {
    /*
    First align to equivalent precision, then check comparison
    */
    let lval, rval: Int
    if lhs.exp > rhs.exp {
        rval = rhs.toInt() << (lhs.exp - rhs.exp)
        lval = lhs.toInt()
    } else if lhs.exp < rhs.exp {
        rval = rhs.toInt()
        lval = lhs.toInt() << (rhs.exp - lhs.exp)
    } else {
        rval = rhs.toInt()
        lval = lhs.toInt()
    }
    var rtrn = lval == rval ? true : false
    rtrn = rhs.nbits != lhs.nbits ? false : rtrn
    return rtrn
}

/**
 * Check if lhs is <= rhs after aligning to 
 * have the same precision.
 *
 * - Returns: true if lhs <= rhs, else false
*/
public func < (lhs: TwoCmplt, rhs: TwoCmplt) -> Bool {
    /*
    First align to equivalent precision, then check comparison
    */
    let lval, rval: Int
    if lhs.exp > rhs.exp {
        rval = rhs.toInt() << (lhs.exp - rhs.exp)
        lval = lhs.toInt()
    } else if lhs.exp < rhs.exp {
        rval = rhs.toInt()
        lval = lhs.toInt() << (rhs.exp - lhs.exp)
    } else {
        rval = rhs.toInt()
        lval = lhs.toInt()
    }
    let rtrn = lval < rval ? true : false
    return rtrn
}

/**
 * Overload < to check if lhs is < rhs after aligning both arguments 
 * to have the same precision.
 *
 * - Parameter lhs: TwoCmplt argument.
 * - Parameter rhs: The other TwoCmplt argument.
 *
 * - Returns Bool: true if lhs < rhs, else false
 */
public func < (lhs: TwoCmplt, rhs: Int) -> Bool {
    /*
    First align to equivalent precision, then check comparison
    */
    let lval, rval: Int
    if lhs.exp > 0 {
        rval = rhs << lhs.exp
        lval = lhs.toInt()
    } else {
        rval = rhs
        lval = lhs.toInt()
    }
    let rtrn = lval < rval ? true : false
    return rtrn
}

// }

/**
 * Overload + to add two TwoCmplt values. 
 * The exp is the larger exp of the two arguments. The other exp is adjusted to match.
 * The nbits is the larger nbits of the two arguments after adjusting for exp.
 * If either argument is signed, the output is signed
 * The crry and ovflw are set if there is a carry or an overflow.
 * The default for States.addMode is .overflow and allows for overflows.
 * If States.addMode = .saturate, then in the case of overflow, the values
 * stored are the maximum or minimum possible values.
 *
 * - Parameter lhs: TwoCmplt argument.
 * - Parameter rhs: The other TwoCmplt argument.
 *
 * - Returns Bool: true if lhs < rhs, else false
*/
/**
 * Change 4 (designer, 2026-12-04): the one add/subtract behind + - += -= (TwoCmplt or Int rhs),
 * the same rules as _addSub in /home/Dropbox/programming/Python/CarrySave/lib/TwosCmpltLib.py.
 * Width: the wider operand's (after aligning exp); signed if either operand is (rule 2).
 * Flags: ovflw = the exact result does not fit nbits with the result's signedness;
 * crry = the carry out of bit nbits-1 of the nbits-bit add pa + pb (subtract: pa + ~pb + 1,
 * so crry = 1 means no borrow), pa and pb being the operands' nbits-bit patterns.
 * States.addMode == .saturate clamps an overflowing result to the nearest representable value.
 */
func addSub(_ lhs: TwoCmplt, _ rval: Int, rnbits: Int, rexp: Int, rsigned: Bool, sub: Bool) -> TwoCmplt {
    let oexp = max(lhs.exp, rexp)
    let a = lhs.sval << (oexp - lhs.exp)
    let b = rval << (oexp - rexp)
    let nbits = max(lhs.nbits + (oexp - lhs.exp), rnbits + (oexp - rexp))
    return addSubVals(a, b, nbits: nbits, exp: oexp, signed: lhs.signed || rsigned, sub: sub)
}

/// The add/subtract on aligned values a, b (a - b when sub), with addSub's flags and saturation.
func addSubVals(_ a: Int, _ b: Int, nbits: Int, exp oexp: Int, signed: Bool, sub: Bool) -> TwoCmplt {
    let mask = (1 << nbits) - 1
    let exact = sub ? a - b : a + b
    let pa = a & mask, pb = b & mask
    let raw = sub ? pa + ((~pb) & mask) + 1 : pa + pb
    var ocmplt = TwoCmplt(value: exact & mask, nbits: nbits, exp: oexp, signed: signed)
    ocmplt.crry = ((raw >> nbits) & 1) == 1
    ocmplt.ovflw = !TwoCmplt.fits(exact, nbits: nbits, signed: signed)
    if ocmplt.ovflw && States.addMode == .saturate {
        ocmplt.value = TwoCmplt.clamp(exact, nbits: nbits, signed: signed) & mask
    }
    return ocmplt
}

public func + (lhs: TwoCmplt, rhs: TwoCmplt) -> TwoCmplt {
    return addSub(lhs, rhs.sval, rnbits: rhs.nbits, rexp: rhs.exp, rsigned: rhs.signed, sub: false)
}

/**
 * Overload + to add a TwoCmplt variable to an Int.
 * The nbits is equal to lhs.nbits. The exp is equal to lhs.exp.
 * The crry and ovflw are set if there is a carry or an overflow.
 * The default for States.addMode is .overflow and allows for overflows.
 * If States.addMode = .saturate, then in the case of overflow, the values
 * stored are the maximum or minimum possible values.
 *
 * - Parameter lhs: TwoCmplt
 * - Parameter rhs: Int
 *
 * - Returns: A new TwoCmplt struct having nbits and exp the same as that of lhs.
 */
public func + (lhs: TwoCmplt, rhs: Int) -> TwoCmplt {
    // The Int is an integer: scaled to lhs.exp; it counts as signed when negative
    return addSub(lhs, rhs << lhs.exp, rnbits: lhs.nbits, rexp: lhs.exp, rsigned: rhs < 0, sub: false)
}

/**
 * Overload * function to multiply lhs by rhs. The default when multiplying
 * two TwoCmplt values is to return a product that has nbits equal to the 
 * sum of the nbits of the two arguments; the precision (exp) is also equal
 * to the sum of the exp's of the two arguments. This can be changed later using >>
 * and TwoCmplt.setExp. However, for filters, sometimes one always wants the exp
 * to be equal to the exp of the lhs argument. This option can be configured by using:
 * Glbls.mltTruncate = true. To return to default operation, use Glbls.mltTruncate = false.
 * Change 6 (designer, 2026-12-04): truncating, the result has max(lhs.nbits, rhs.nbits) bits, the top
 * bits of the full product: (a * b) >> min(lhs.nbits, rhs.nbits) (was lhs.nbits, >> rhs.nbits).
 *
 * - Parameter lhs: TwoCmplt argument to be "multiplied"
 * - Parameter rhs: The other TwoCmplt argument to be "multiplied"
 *
 * - Returns TwoCmplt: having nbits = lhs.nbits + rhs.nbits, and exp = lhs.exp + rhs.exp.
 */

public func * (lhs: TwoCmplt, rhs: TwoCmplt) -> TwoCmplt {
    /*
    Default mode for multiply is return full size that
    can be truncated seperately as needed. When using Glbls.mltTruncate mode,
    it is the user's responsibility that Glbls.mltTruncate is set in a thread-safe manner
    Glbls.mltTruncate mode is often used for filters where lhs is signal value, and
    rhs is coefficient. The coefficient would often be specified as having both nbits
    and exp having the same value. This means the coefficients are necessarilly
    less than 1, and in this case the values should always be set using hex with all bits
    specified for clarity (although the msb's might be 0's) 
    */
    let nbits: Int
    let exp: Int
    let signed: Bool
    let val: Int
    let shift: Int

    signed = (lhs.signed || rhs.signed) ? true: false

    if Glbls.mltTruncate {
        shift = min(lhs.nbits, rhs.nbits)
        nbits = max(lhs.nbits, rhs.nbits)
        exp = lhs.exp
        val = (lhs.sval * rhs.sval) >> shift  // change 3: signed values, not bit patterns
    } else {
        nbits = lhs.nbits + rhs.nbits
        exp = lhs.exp + rhs.exp
        val = lhs.sval * rhs.sval  // change 3: signed values, not bit patterns
    }
    var ocmplt = TwoCmplt(value: val & ((1 << nbits) - 1), nbits: nbits, exp: exp, signed: signed)
    ocmplt.ovflw = !TwoCmplt.fits(val, nbits: nbits, signed: signed)  // change 4
    return ocmplt
}

/**
 * Overload += to add two two's complement integers
 * The exp is the larger exp of the two arguments. The other exp is
 * adjusted to match before doing the addition.
 * The nbits is the larger nbits of the two arguments after adjusting for exp.
 * If either argument is signed, the output is signed
 * The crry and ovflw are set if there is a carry or an overflow.
 * The default for States.addMode is .overflow and allows for overflows.
 * If States.addMode = .saturate, then in the case of overflow, the values
 * stored are the maximum or minimum possible values.
 *
 * - Parameter lhs: TwoCmplt
 * - Parameter rhs: Int
 *
 */
public func += (lhs: inout TwoCmplt, rhs: TwoCmplt) {
    lhs = lhs + rhs
}

/**
 * Overload += to add a TwoCmplt variable to an Int.
 * The nbits is equal to lhs.nbits. The exp is equal to lhs.exp.
 * The crry and ovflw are set if there is a carry or an overflow.
 * The default for States.addMode is .overflow and allows for overflows.
 * If States.addMode = .saturate, then in the case of overflow, the values
 * stored are the maximum or minimum possible values.
 *
 * - Parameter lhs: TwoCmplt
 * - Parameter rhs: Int
 *
 */
public func += (lhs: inout TwoCmplt, rhs: Int) {
    lhs = lhs + rhs
}

/**
 * Overload - to subract rhs two's complement integer from lhs two's complement integer.
 * The exp is the larger exp of the two arguments. The other exp is adjusted to match.
 * The nbits is the larger nbits of the two arguments after adjusting.
 * If either argument is signed, the output is signed.
 * The crry and ovflw are set if there is a carry or an overflow.
 * The default for States.addMode is .overflow and allows for overflows.
 * If States.addMode = .saturate, then in the case of overflow, the values
 * stored are the maximum or minimum possible values.
 *
 * - Returns: A new TwoCmplt output.
 */
public func - (lhs: TwoCmplt, rhs: TwoCmplt) -> TwoCmplt {
    return addSub(lhs, rhs.sval, rnbits: rhs.nbits, rexp: rhs.exp, rsigned: rhs.signed, sub: true)
}

/**
 * Overload - to subtract an Int from a TwoCmplt value. 
 * The exp and signed are inherited from the lhs.
 * The nbits is also that of the lhs.
 * The crry and ovflw are set if there is a carry or an overflow.
 * The default for States.addMode is .overflow and allows for overflows.
 * If States.addMode = .saturate, then in the case of overflow, the values
 * stored are the maximum or minimum possible values.
 *
 * - Parameter lhs: TwoCmplt argument.
 * - Parameter rhs: Int.
 *
 * - Returns TwoCmplt: lhs - rhs
*/
public func - (lhs: TwoCmplt, rhs: Int) -> TwoCmplt {
    return addSub(lhs, rhs << lhs.exp, rnbits: lhs.nbits, rexp: lhs.exp, rsigned: rhs < 0, sub: true)
}

/**
 * Overload -= to subract rhs two's complement integer from lhs two's complement integer.
 * The exp is the larger exp of the two arguments. The other exp is adjusted to match.
 * The nbits is the larger nbits of the two arguments after adjusting.
 * If either argument is signed, the output is signed.
 * The crry and ovflw are set if there is a carry or an overflow.
 * The default for States.addMode is .overflow and allows for overflows.
 * If States.addMode = .saturate, then in the case of overflow, the values
 * stored are the maximum or minimum possible values.
 *
 */
public func -= (lhs: inout TwoCmplt, rhs: TwoCmplt) {
    lhs = lhs - rhs
}

/**
 * Overload - to subtract an Int from a TwoCmplt variable.
 * The nbits is equal to lhs.nbits. The exp is equal to lhs.exp.
 * The crry and ovflw are set if there is a carry or an overflow.
 * The default for States.addMode is .overflow and allows for overflows.
 * If States.addMode = .saturate, then in the case of overflow, the values
 * stored are the maximum or minimum possible values.
 *
 * - Parameter lhs: TwoCmplt
 * - Parameter rhs: Int
 *
 */
public func -= (lhs: inout TwoCmplt, rhs: Int) {
    lhs = lhs - rhs
}

/**
 * Overload the unary - operator to negate a TwoCmplt integer.
 *
 * - Returns: A new TwoCmplt struct.
 */
public prefix func - (reg: TwoCmplt) -> TwoCmplt {
    // Result signed; ovflw when -value does not fit (e.g. -(-128) in 8 bits) (change 4)
    let exact = -reg.sval
    var ocmplt = TwoCmplt(value: exact & ((1 << reg.nbits) - 1), nbits: reg.nbits, exp: reg.exp, signed: true)
    ocmplt.ovflw = !TwoCmplt.fits(exact, nbits: reg.nbits, signed: true)
    return ocmplt
}

/**
 * absolute value of self.value
 *
 *
 * - Returns TwoCmplt: were value is always positive
public func abs(_ reg: TwoCmplt) -> TwoCmplt {
    let ocmplt = (reg.toInt() < 0) ? -reg : reg
    return ocmplt
}
 */

/**
 * Overload != to check if lhs is not equal to rhs after aligning so 
 * both parameters have the same precision (exp).
 *
 * - Returns: false if both have the same value, else true
 */
public func != (lhs: TwoCmplt, rhs: TwoCmplt) -> Bool {
    // 2026-12-04: exactly not == (it ignored nbits, which == compares)
    return !(lhs == rhs)
}

/// == with an Int compares the value only (as Python), like < with an Int
public func == (lhs: TwoCmplt, rhs: Int) -> Bool {
    return lhs.toInt() == rhs
}

public func != (lhs: TwoCmplt, rhs: Int) -> Bool {
    return !(lhs == rhs)
}

/// Int on the left (as Python): + and * commute; Int - TwoCmplt has rhs's width
public func + (lhs: Int, rhs: TwoCmplt) -> TwoCmplt {
    return rhs + lhs
}

public func * (lhs: Int, rhs: TwoCmplt) -> TwoCmplt {
    return rhs * lhs
}

public func - (lhs: Int, rhs: TwoCmplt) -> TwoCmplt {
    return addSubVals(lhs << rhs.exp, rhs.sval, nbits: rhs.nbits, exp: rhs.exp,
                      signed: rhs.signed || lhs < 0, sub: true)
}

/**
 * Check if lhs is <= rhs after aligning to 
 * have the same precision.
 *
 * - Returns: true if lhs <= rhs, else false
*/
public func <= (lhs: TwoCmplt, rhs: TwoCmplt) -> Bool {
    /*
    First align to equivalent precision, then check comparison
    */
    let lval, rval: Int
    if lhs.exp > rhs.exp {
        rval = rhs.toInt() << (lhs.exp - rhs.exp)
        lval = lhs.toInt()
    } else if lhs.exp < rhs.exp {
        rval = rhs.toInt()
        lval = lhs.toInt() << (rhs.exp - lhs.exp)
    } else {
        rval = rhs.toInt()
        lval = lhs.toInt()
    }
    let rtrn = lval <= rval ? true : false
    return rtrn
}

/**
 * Check if lhs is <= rhs after aligning to 
 * have the same precision.
 *
 * - Returns: true if lhs <= rhs, else false
*/
public func <= (lhs: TwoCmplt, rhs: Int) -> Bool {
    /*
    First align to equivalent precision, then check comparison
    */
    let lval, rval: Int
    if lhs.exp > 0 {
        rval = rhs << lhs.exp
        lval = lhs.toInt()
    } else {
        rval = rhs
        lval = lhs.toInt()
    }
    let rtrn = lval <= rval ? true : false
    return rtrn
}

/**
 * Check if lhs is > rhs after aligning to 
 * have the same precision.
 *
 * - Returns: true if lhs <= rhs, else false
*/
public func > (lhs: TwoCmplt, rhs: TwoCmplt) -> Bool {
    /*
    First align to equivalent precision, then check comparison
    */
    let lval, rval: Int
    if lhs.exp > rhs.exp {
        rval = rhs.toInt() << (lhs.exp - rhs.exp)
        lval = lhs.toInt()
    } else if lhs.exp < rhs.exp {
        rval = rhs.toInt()
        lval = lhs.toInt() << (rhs.exp - lhs.exp)
    } else {
        rval = rhs.toInt()
        lval = lhs.toInt()
    }
    let rtrn = lval > rval ? true : false
    return rtrn
}

/**
 * Check if lhs is > rhs after aligning to 
 * have the same precision.
 *
 * - Returns: true if lhs <= rhs, else false
*/
public func > (lhs: TwoCmplt, rhs: Int) -> Bool {
    /*
    First align to equivalent precision, then check comparison
    */
    let lval, rval: Int
    if lhs.exp > 0 {
        rval = rhs << lhs.exp
        lval = lhs.toInt()
    } else {
        rval = rhs
        lval = lhs.toInt()
    }
    let rtrn = lval > rval ? true : false
    return rtrn
}

/**
 * Check if lhs is >= rhs after aligning to 
 * have the same precision.
 *
 * - Returns: true if lhs <= rhs, else false
*/
public func >= (lhs: TwoCmplt, rhs: TwoCmplt) -> Bool {
    /*
    First align to equivalent precision, then check comparison
    */
    let lval, rval: Int
    if lhs.exp > rhs.exp {
        rval = rhs.toInt() << (lhs.exp - rhs.exp)
        lval = lhs.toInt()
    } else if lhs.exp < rhs.exp {
        rval = rhs.toInt()
        lval = lhs.toInt() << (rhs.exp - lhs.exp)
    } else {
        rval = rhs.toInt()
        lval = lhs.toInt()
    }
    let rtrn = lval >= rval ? true : false
    return rtrn
}

/**
 * Check if lhs is >= rhs after aligning to 
 * have the same precision.
 *
 * - Returns: true if lhs <= rhs, else false
*/
public func >= (lhs: TwoCmplt, rhs: Int) -> Bool {
    /*
    First align to equivalent precision, then check comparison
    */
    let lval, rval: Int
    if lhs.exp > 0 {
        rval = rhs << lhs.exp
        lval = lhs.toInt()
    } else {
        rval = rhs
        lval = lhs.toInt()
    }
    let rtrn = lval >= rval ? true : false
    return rtrn
}

/**
 * Overloads << to do a logic shift left; the operation could truncate most significant bits 
 * which sets ovflw true for the returned TwoCmplt struct
 *.
 * - Returns new: TwoCmplt after shift
 */
public func << (lhs: TwoCmplt, shift: Int) -> TwoCmplt {
    // Change 4: never widens; ovflw when the exact result value * 2^shift does not fit lhs.nbits
    // A shift of nbits or more leaves 0 and overflows unless the value is 0 (sval << 64 would be 0)
    let big = shift >= lhs.nbits
    let exact = big ? 0 : lhs.sval << shift
    var ocmplt = TwoCmplt(value: exact & ((1 << lhs.nbits) - 1), nbits: lhs.nbits, exp: lhs.exp,
        signed: lhs.signed)
    ocmplt.ovflw = big ? lhs.sval != 0 : !TwoCmplt.fits(exact, nbits: lhs.nbits, signed: lhs.signed)
    return ocmplt
}

/**
 * Overloads >> arithmetic shift right.
 * The operations extends sign bits if lhs is signed and negative
 * similar to the >>> operator in verilog.
 *
 * - Returns new: TwoCmplt after shift
 */
public func >> (lhs: TwoCmplt, shift: Int) -> TwoCmplt {
    // Arithmetic shift of the signed value (an unsigned value fills with 0s), as Python.
    // 2026-12-04: on sval; a shift of 63 or more gives 0 or -1 (was: wrong fill for shift > nbits)
    let val = lhs.sval >> Swift.min(shift, 63)
    return TwoCmplt(value: val & ((1 << lhs.nbits) - 1), nbits: lhs.nbits, exp: lhs.exp, signed: lhs.signed)
}
/**
 * Overload * function to multiply lhs by rhs when the rhs is an Int.
 * The nbits of the returned product will be the same as lhs.nbits.
 * The exp of the product is equal to lhs.exp
 *
 * - Parameter lhs: TwoCmplt argument to be "multiplied"
 * - Parameter rhs: The other TwoCmplt argument to be "multiplies"
 *
 * - Returns TwoCmplt: having nbits and exp the same as lhs
 */

public func * (lhs: TwoCmplt, rhs: Int) -> TwoCmplt {
    // Change 3 (2026-12-04), as the Python library: the Int becomes a TwoCmplt of lhs's width and
    // signedness (a negative Int is signed), then the TwoCmplt product applies. The old width,
    // lhs.nbits + rhs's bit count, was lhs.nbits + 64 for a negative Int and overflowed 1 << nbits.
    return lhs * TwoCmplt(value: rhs, nbits: lhs.nbits, signed: lhs.signed)
}

/**
 * Overload / function to divide lhs by rhs when the rhs is an Int.
 * The nbits of the returned product will be the same as lhs.nbits.
 * The exp of the product is equal to lhs.exp
 *
 * - Parameter lhs: TwoCmplt argument to be "divided"
 * - Parameter rhs: The other TwoCmplt argument to be the divisor
 *
 * - Returns TwoCmplt: having nbits and exp the same as lhs
 */

public func / (lhs: TwoCmplt, rhs: TwoCmplt) -> TwoCmplt {
    // Integer quotient truncated toward zero; the wider width; signed if either is.
    // Divide by 0 saturates (signed: the largest value if lhs > 0, else the most negative;
    // unsigned: all ones) and sets ovflw. Same as Python __truediv__ (2026-12-04).
    let lval = lhs.sval
    let rval = rhs.sval
    let nbits = max(lhs.nbits, rhs.nbits)  // change 6
    let signed = lhs.signed || rhs.signed  // rule 2
    let val: Int
    if rval == 0 {
        val = signed ? (lval > 0 ? (1<<(nbits - 1)) - 1 : -(1<<(nbits - 1))) : (1<<nbits) - 1
    } else {
        val = lval / rval
    }
    var ocmplt = TwoCmplt(value: val & ((1<<nbits)-1), nbits: nbits, exp: lhs.exp, signed: signed)
    ocmplt.ovflw = rval == 0 || !TwoCmplt.fits(val, nbits: nbits, signed: signed)  // change 4
    return ocmplt
}

/// / and % with an Int: the Int becomes a TwoCmplt of lhs's width and signedness (as * and Python)
public func / (lhs: TwoCmplt, rhs: Int) -> TwoCmplt {
    return lhs / TwoCmplt(value: rhs, nbits: lhs.nbits, signed: lhs.signed)
}

public func % (lhs: TwoCmplt, rhs: Int) -> TwoCmplt {
    return lhs % TwoCmplt(value: rhs, nbits: lhs.nbits, signed: lhs.signed)
}
/**
 * Overload & function to module divide lhs by rhs when the rhs is an Int.
 * The nbits of the returned product will be the same as lhs.nbits.
 * The exp of the product is equal to lhs.exp
 *
 * - Parameter lhs: TwoCmplt argument to be the divisor"
 * - Parameter rhs: The other TwoCmplt argument to be "multiplies"
 *
 * - Returns TwoCmplt: having nbits and exp the same as lhs
 */

public func % (lhs: TwoCmplt, rhs: TwoCmplt) -> TwoCmplt {
    // Perform two’s complement addition
    let lval = lhs.sval
    let rval = rhs.sval
    let nbits = max(lhs.nbits, rhs.nbits)  // change 6
    let oexp = lhs.exp
    precondition(rval != 0, "TwoCmplt % 0")  // as Python's ZeroDivisionError
    let val: Int
    val = lval % rval  // sign of lhs, as Python __mod__
    let oval: Int = val&((1<<nbits)-1)
    let signed = lhs.signed || rhs.signed  // rule 2
    let ocmplt = TwoCmplt(value: oval, nbits: nbits, exp: oexp, signed: signed)
    return ocmplt
}

/**
 * Overload unary ~ operator which inverts all the bits of the reg argument.
 *
 * - Parameter reg: contains the bits to be inverted
 *
 * - Returns TwoCmplt: with inverted bits
 */
public prefix func ~ (reg: TwoCmplt) -> TwoCmplt {
    let msk = (1 << reg.nbits) - 1
    let val = (~reg.value) & msk
    let ocmplt = TwoCmplt(value: val, nbits: reg.nbits, exp: reg.exp, signed: reg.signed)
    return ocmplt
}

/**
 * Overload  & function to do "and" of bits of lhs and rhs.
 * Generally lhs and rhs will be the same size. It's up to the user
 * to ensure equal sizes; it's not enforced. 
 *
 * - Parameter lhs: TwoCmplt arguments to "anded"
 * - Parameter rhs: The other TwoCmplt value to be "anded"
 *
 *   Normally, it should be ensured that rhs.nbits == lhs.nbits; not checked
 *
 * - Returns TwoCmplt: having nbits and exp the same as lhs
 */
public func & (lhs: TwoCmplt, rhs: TwoCmplt) -> TwoCmplt {
    // Change 6: the wider operand's width; a narrower signed operand is sign-extended first (as Python)
    let nbits = max(lhs.nbits, rhs.nbits)
    let val = (lhs.sval & rhs.sval) & ((1 << nbits) - 1)
    let ocmplt = TwoCmplt(value: val, nbits: nbits, exp: lhs.exp, signed: lhs.signed || rhs.signed)
    return ocmplt
}

/**
 * Overload  & function to do "and" of bits of lhs and rhs where rhs is Int.
 *
 * - Parameter lhs: TwoCmplt arguments to "anded"
 * - Parameter rhs: An Int value to be "anded"
 *
 * - Returns TwoCmplt: having nbits and exp the same as lhs
 */
public func & (lhs: TwoCmplt, rhs: Int) -> TwoCmplt {
    let val = lhs.value & rhs
    let ocmplt = TwoCmplt(value: val, nbits: lhs.nbits, exp: lhs.exp, signed: lhs.signed || rhs < 0)
    return ocmplt
}

/**
 * overload  | function to do "or" of bits of lhs and rhs
 * generally lhs and rhs will be the same size. It's up to the user
 * to ensure this; it's not enforced. 
 *
 * - Parameter lhs: TwoCmplt argument to be "ored"
 * - Parameter rhs: The other TwoCmplt value to be "ored"
 *
 * - Returns TwoCmplt: having nbits and exp the same as lhs
 */
public func | (lhs: TwoCmplt, rhs: TwoCmplt) -> TwoCmplt {
    // Change 6: the wider operand's width; a narrower signed operand is sign-extended first (as Python)
    let nbits = max(lhs.nbits, rhs.nbits)
    let val = (lhs.sval | rhs.sval) & ((1 << nbits) - 1)
    let ocmplt = TwoCmplt(value: val, nbits: nbits, exp: lhs.exp, signed: lhs.signed || rhs.signed)
    return ocmplt
}

/**
 * Overload  | function to do "or" of bits of lhs and rhs where rhs is Int.
 *
 * - Parameter lhs: TwoCmplt arguments to "ored"
 * - Parameter rhs: An Int value to be "ored"
 *
 * - Returns TwoCmplt: having nbits and exp the same as lhs
 */
public func | (lhs: TwoCmplt, rhs: Int) -> TwoCmplt {
    let val = lhs.value | rhs
    let ocmplt = TwoCmplt(value: val, nbits: lhs.nbits, exp: lhs.exp, signed: lhs.signed || rhs < 0)
    return ocmplt
}

/**
 * overload  ^ function to do "exor" of bits of lhs and rhs
 * generally lhs and rhs will be the same size. It's up to the user
 * to ensure this; it's not enforced. 
 *
 * - Parameter lhs: TwoCmplt argument to be "exored"
 * - Parameter rhs: The other TwoCmplt argument to be "exored"
 *
 * - Returns TwoCmplt: having nbits and exp the same as lhs
 */
public func ^ (lhs: TwoCmplt, rhs: TwoCmplt) -> TwoCmplt {
    // Change 6: the wider operand's width; a narrower signed operand is sign-extended first (as Python)
    let nbits = max(lhs.nbits, rhs.nbits)
    let val = (lhs.sval ^ rhs.sval) & ((1 << nbits) - 1)
    let ocmplt = TwoCmplt(value: val, nbits: nbits, exp: lhs.exp, signed: lhs.signed || rhs.signed)
    return ocmplt
}

/**
 * Overload  ^ function to do "exor" of bits of lhs and rhs where rhs is Int.
 *
 * - Parameter lhs: TwoCmplt arguments to "exored"
 * - Parameter rhs: An Int value to be "exored"
 *
 * - Returns TwoCmplt: having nbits and exp the same as lhs
 */
public func ^ (lhs: TwoCmplt, rhs: Int) -> TwoCmplt {
    let val = lhs.value ^ rhs
    let ocmplt = TwoCmplt(value: val, nbits: lhs.nbits, exp: lhs.exp, signed: lhs.signed || rhs < 0)
    return ocmplt
}

/**
 * This is a unary operator to do an "and" reduction of bits of parameter reg.
 * The preferred symbol "&" could not be used as it is used in Swift for inout
 * parameters.
 *
 * - Parameter reg: contains the bits to be "anded"
 *
 * - Returns Int:
 */
public prefix func && (reg: TwoCmplt) -> Int {
    // Note we can't use the preferred '&' as it is used for inout arguments of funcs
    let mask = (1<<reg.nbits) - 1
    let rtrn = (reg.value & mask) == mask ? 1 : 0
    return rtrn
}

/**
 * Overload | unary operator to do an "or" reduction of the bits of reg argument.
 *
 * - Parameter reg: contains the bits to be "ored"
 *
 * - Returns Int:
 */
public prefix func | (reg: TwoCmplt) -> Int {
    let rtrn = reg.value == 0 ? 0 : 1
    return rtrn
}

/**
 * Overload unary ^ operator to do an "exor" reduction of bits of reg
 * returns a 1 if there are an odd number of 1's in reg
 *
 * - Parameter reg: contains the bits to be "anded"
 *
 * - Returns Int:
 */
public prefix func ^ (reg: TwoCmplt) -> Int {
    let nones = reg.value.nonzeroBitCount
    let rtrn = (nones % 2) == 0 ? 0 : 1
    return rtrn
}



/// Floor division as a free function (designer, 2026-12-04): floorDiv(a, b) == a.floorDiv(b),
/// Python's a // b. Swift cannot spell it //, which starts a comment.
public func floorDiv(_ lhs: TwoCmplt, _ rhs: TwoCmplt) -> TwoCmplt {
    return lhs.floorDiv(rhs)
}

public func floorDiv(_ lhs: TwoCmplt, _ rhs: Int) -> TwoCmplt {
    return lhs.floorDiv(rhs)
}

/// Floor remainder as a free function: floorMod(a, b) == a.floorMod(b) (sign of the divisor)
public func floorMod(_ lhs: TwoCmplt, _ rhs: TwoCmplt) -> TwoCmplt {
    return lhs.floorMod(rhs)
}

public func floorMod(_ lhs: TwoCmplt, _ rhs: Int) -> TwoCmplt {
    return lhs.floorMod(rhs)
}
