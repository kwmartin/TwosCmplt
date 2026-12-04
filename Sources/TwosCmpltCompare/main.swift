// TwosCmpltCompare CASES.json RESULTS.json
//
// Computes every case written by /home/Dropbox/programming/Python/CarrySave/tools/cmp_swift_twoscmplt.py
// with this library and writes one result per case, in order, for that tool to compare with the
// Python library (/home/Dropbox/programming/Python/CarrySave/lib/TwosCmpltLib.py).
//
// A case: {"op": name, "a": [pattern, nbits, signed 0/1], "b": [...], "i": Int, "k": Int, "k2": Int,
//          "segs": [[pattern, nbits, signed] or Int, ...], "list": [[...], ...]}
// A result: a TwoCmplt {"v", "n", "s", "o", "c", "z"}, a pair {"p": [r, r]}, or a scalar {"x": value}.
// The op names and their meaning are listed in OPS in the Python tool; both sides must agree.

import Foundation
import SharedTypes
import TwosCmplt

func tc(_ a: Any?) -> TwoCmplt {
    let a = a as! [Any]
    return TwoCmplt(value: a[0] as! Int, nbits: a[1] as! Int, signed: (a[2] as! Int) != 0)
}

func enc(_ x: TwoCmplt) -> [String: Any] {
    ["v": x.value, "n": x.nbits, "s": x.signed, "o": x.ovflw, "c": x.crry, "z": x.zero]
}

func compute(_ c: [String: Any]) -> [String: Any] {
    let op = c["op"] as! String
    let a = c["a"].map { tc($0) }
    let b = c["b"].map { tc($0) }
    let i = c["i"] as? Int ?? 0
    let k = c["k"] as? Int ?? 0
    let k2 = c["k2"] as? Int ?? 0
    switch op {
    // two TwoCmplt operands
    case "add": return enc(a! + b!)
    case "sub": return enc(a! - b!)
    case "mul": return enc(a! * b!)
    case "div": return enc(a! / b!)
    case "mod": return enc(a! % b!)
    case "fdiv": return enc(a!.floorDiv(b!))
    case "fmod": return enc(a!.floorMod(b!))
    case "and": return enc(a! & b!)
    case "or": return enc(a! | b!)
    case "xor": return enc(a! ^ b!)
    case "eq": return ["x": a! == b!]
    case "ne": return ["x": a! != b!]
    case "lt": return ["x": a! < b!]
    case "le": return ["x": a! <= b!]
    case "gt": return ["x": a! > b!]
    case "ge": return ["x": a! >= b!]
    case "iadd": var x = a!; x += b!; return enc(x)
    case "isub": var x = a!; x -= b!; return enc(x)
    case "join": return enc(a!.joinBts(reg: b!))
    case "csa":
        let r = TwoCmplt.csAdd(csin: [a!, b!, tc(c["c3"])])
        return ["p": [enc(r.sum), enc(r.crry)]]
    case "multN": return enc(TwoCmplt.multN(lhs: a!, rhs: b!, rshift: k))
    case "multNt":
        States.roundMode = .trunc
        defer { States.roundMode = .round }
        return enc(TwoCmplt.multN(lhs: a!, rhs: b!, rshift: k))
    case "mulT":
        Glbls.mltTruncate = true
        defer { Glbls.mltTruncate = false }
        return enc(a! * b!)
    case "addS":
        States.addMode = .saturate
        defer { States.addMode = .overflow }
        return enc(a! + b!)
    case "subS":
        States.addMode = .saturate
        defer { States.addMode = .overflow }
        return enc(a! - b!)
    // a TwoCmplt and an Int
    case "addI": return enc(a! + i)
    case "subI": return enc(a! - i)
    case "mulI": return enc(a! * i)
    case "divI": return enc(a! / i)
    case "modI": return enc(a! % i)
    case "fdivI": return enc(a!.floorDiv(i))
    case "fmodI": return enc(a!.floorMod(i))
    case "andI": return enc(a! & i)
    case "orI": return enc(a! | i)
    case "xorI": return enc(a! ^ i)
    case "eqI": return ["x": a! == i]
    case "neI": return ["x": a! != i]
    case "ltI": return ["x": a! < i]
    case "leI": return ["x": a! <= i]
    case "gtI": return ["x": a! > i]
    case "geI": return ["x": a! >= i]
    case "iaddI": var x = a!; x += i; return enc(x)
    case "isubI": var x = a!; x -= i; return enc(x)
    case "raddI": return enc(i + a!)
    case "rsubI": return enc(i - a!)
    case "rmulI": return enc(i * a!)
    // one TwoCmplt
    case "neg": return enc(-a!)
    case "inv": return enc(~a!)
    case "abs": return enc(a!.abs())
    case "shl": return enc(a! << k)
    case "shr": return enc(a! >> k)
    case "sgnd": return enc(a!.sgnd())
    case "unsgnd": return enc(a!.unsgnd())
    case "resize": return enc(a!.resize(k))
    case "trunc": return enc(a!.trunc(k))
    case "slct": return enc(a!.slctBts(k, k2))
    case "selBit": return ["x": a!.selBit(n: k)]
    case "selBits": return enc(a!.selBits(n1: k, n2: k2))
    case "andR": return ["x": a!.andR()]
    case "orR": return ["x": a!.orR()]
    case "xorR": return ["x": a!.xorR()]
    case "toDbl": return ["x": a!.toDbl()]
    case "hex": return ["x": a!.hex()]
    case "bin": return ["x": a!.bin()]
    case "getBts": return enc(a!.getBts())
    case "setBit": var x = a!; return enc(x.setBit(k2, n1: k))
    case "setBits": var x = a!; return enc(x.setBits(i, n1: k, n2: k2))
    case "set": var x = a!; return enc(x.set(i))
    case "setNbits": var x = a!; return enc(x.setNbits(k))
    case "setNbitsNM": return enc(a!.setNbits(nbits: k))
    // lists
    case "concat":
        let segs: [MixedValue] = (c["segs"] as! [Any]).map { s in
            if let n = s as? Int { return .int(n) }
            return .two(tc(s))
        }
        return enc(TwoCmplt.concatSegs(segs: segs))
    case "csAddN": return enc(TwoCmplt.csAddN(csin: (c["list"] as! [Any]).map { tc($0) }))
    case "csAdd2Subt1": return enc(TwoCmplt.csAdd2Subt1(csin: (c["list"] as! [Any]).map { tc($0) }))
    case "csAdd3Subt1": return enc(TwoCmplt.csAdd3Subt1(csin: (c["list"] as! [Any]).map { tc($0) }))
    default:
        return ["err": "unknown op \(op)"]
    }
}

let args = CommandLine.arguments
guard args.count == 3 else {
    FileHandle.standardError.write("usage: TwosCmpltCompare CASES.json RESULTS.json\n".data(using: .utf8)!)
    exit(2)
}
let cases = try JSONSerialization.jsonObject(with: Data(contentsOf: URL(fileURLWithPath: args[1]))) as! [[String: Any]]
let results = cases.map { compute($0) }
try JSONSerialization.data(withJSONObject: results).write(to: URL(fileURLWithPath: args[2]))
print("TwosCmpltCompare: \(results.count) cases computed")
