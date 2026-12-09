// TwosCmpltVectors VECTOR_YAML
//
// Runs the unit-test vectors of tests/twoscmplt_vectors.yaml (CarrySave repo,
// /home/Dropbox/programming/Python/CarrySave) against this library: every case is computed here
// and compared, field by field, with the frozen expectation (generated from the Python reference,
// lib/TwosCmpltLib.py). The Python runner of the same vector file is CarrySave
// tests/test_twoscmplt_vectors.py; a Julia runner will read the same file.
//
// A case: {"id", "op", "a"/"b"/"c3": {v, n, s}, "i"/"k"/"k2": Int, "segs": [operand or Int],
//          "list": [operand], "expect": {...}}
// expect: a TwoCmplt {"v", "n", "s", "o", "c", "z"}, a pair {"p": [r, r]}, or a scalar {"x"}.
// The op names and their meaning are listed in OPS in CarrySave tools/cmp_swift_twoscmplt.py;
// the switch below mirrors Sources/TwosCmpltCompare/main.swift.

import Foundation
import SharedTypes
import TwosCmplt
import Yams

func tcD(_ d: Any?) -> TwoCmplt {
    let a = d as! [String: Any]
    return TwoCmplt(value: a["v"] as! Int, nbits: a["n"] as! Int, signed: a["s"] as! Bool)
}

func enc(_ x: TwoCmplt) -> [String: Any] {
    ["v": x.value, "n": x.nbits, "s": x.signed, "o": x.ovflw, "c": x.crry, "z": x.zero]
}

func compute(_ c: [String: Any]) -> [String: Any] {
    let op = c["op"] as! String
    let a = c["a"].map { tcD($0) }
    let b = c["b"].map { tcD($0) }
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
        let r = TwoCmplt.csAdd(csin: [a!, b!, tcD(c["c3"])])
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
            return .two(tcD(s))
        }
        return enc(TwoCmplt.concatSegs(segs: segs))
    case "csAddN": return enc(TwoCmplt.csAddN(csin: (c["list"] as! [Any]).map { tcD($0) }))
    case "csAdd2Subt1": return enc(TwoCmplt.csAdd2Subt1(csin: (c["list"] as! [Any]).map { tcD($0) }))
    case "csAdd3Subt1": return enc(TwoCmplt.csAdd3Subt1(csin: (c["list"] as! [Any]).map { tcD($0) }))
    default:
        return ["err": "unknown op \(op)"]
    }
}

func scalarEq(_ x: Any, _ y: Any) -> Bool {
    if let x = x as? Bool, let y = y as? Bool { return x == y }
    if let x = x as? Int, let y = y as? Int { return x == y }
    if let x = x as? Double, let y = y as? Double { return x == y }
    if let x = x as? Double, let y = y as? Int { return x == Double(y) }
    if let x = x as? Int, let y = y as? Double { return Double(x) == y }
    if let x = x as? String, let y = y as? String { return x == y }
    return false
}

func fieldsDiffer(_ got: Any, _ want: Any) -> [String] {
    guard let g = got as? [String: Any], let w = want as? [String: Any] else { return ["kind"] }
    if g.keys.sorted() != w.keys.sorted() { return ["kind"] }
    var out = [String]()
    for key in g.keys.sorted() {
        if key == "p" {
            let gp = g["p"] as! [[String: Any]], wp = w["p"] as! [[String: Any]]
            for (j, pair) in zip(gp, wp).enumerated() {
                for f in fieldsDiffer(pair.0, pair.1) { out.append("\(j).\(f)") }
            }
        } else if !scalarEq(g[key], w[key]) {
            out.append(key)
        }
    }
    return out
}

let args = CommandLine.arguments
guard args.count == 2 else {
    FileHandle.standardError.write("usage: TwosCmpltVectors VECTOR_YAML\n".data(using: .utf8)!)
    exit(2)
}
let text = try String(contentsOfFile: args[1], encoding: .utf8)
guard let doc = try Yams.load(yaml: text) as? [String: Any],
      let cases = doc["cases"] as? [[String: Any]] else {
    FileHandle.standardError.write("cannot read the vector file\n".data(using: .utf8)!)
    exit(2)
}
var fails = 0
for c in cases {
    let got = compute(c)
    let diff = fieldsDiffer(got, c["expect"] as Any)
    if !diff.isEmpty {
        fails += 1
        if fails <= 20 {
            print("FAIL \(c["id"] as? String ?? "?") \(c["op"] as! String): \(diff)")
            print("  got  \(got)")
            print("  want \(c["expect"]!)")
        }
    }
}
print("TwosCmpltVectors: \(cases.count) cases, \(fails) failures")
exit(fails == 0 ? 0 : 1)