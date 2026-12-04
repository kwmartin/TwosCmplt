// LDI_RSNTR4's bit-exact integer model: a Swift port of CarrySave's route-B model (designer, 2026-12-04; plan
// ~/.claude/plans/ldi-rsntr4-swift-model-2026-12-04.md). Each function below is the Python one of the same name in
//   CarrySave/models/ldi_resonator/ldi_rsntr4_model.py   sx, table, mult24, v2g, mult, sweep
//   CarrySave/models/ldi_resonator/ldi_reference_bbit.py  coef (refCoef), run (refRun), measure (Spectrum.swift)
//   CarrySave/models/ldi_resonator/ldi_rsntr3_model.py   coefficients
// and reads the same YAML files, in place and read-only: ldi_rsntr4_model.yaml (cases, n, skip, start, b24_spur,
// limit_db, texts, guard_bits, sweep), ldi_rsntr3_model.yaml (case definitions, start, paths.simlib).
// Python's round() rounds half to even: every round here is .rounded(.toNearestOrEven).
import Foundation
import Yams

public enum LdiRsntr4 {

    // MARK: - Files and settings

    public static let carrySave = URL(fileURLWithPath: "/home/Dropbox/programming/Python/CarrySave")
    public static let modelDir = carrySave.appendingPathComponent("models/ldi_resonator")

    public static func loadYaml(_ url: URL) -> [String: Any] {
        guard let text = try? String(contentsOf: url, encoding: .utf8),
              let dct = (try? Yams.load(yaml: text)) as? [String: Any] else {
            preconditionFailure("cannot read YAML \(url.path)")
        }
        return dct
    }

    /// ldi_rsntr4_model.yaml (Python CFG)
    nonisolated(unsafe) public static let cfg = loadYaml(modelDir.appendingPathComponent("ldi_rsntr4_model.yaml"))
    /// ldi_rsntr3_model.yaml (Python L.CFG)
    nonisolated(unsafe) public static let cfg3 = loadYaml(modelDir.appendingPathComponent("ldi_rsntr3_model.yaml"))
    /// text and text2 of ldi_rsntr4_model.yaml (Python T)
    nonisolated(unsafe) public static let texts: [String: String] = {
        var t = cfg["text"] as! [String: String]
        for (k, v) in cfg["text2"] as! [String: String] { t[k] = v }
        return t
    }()
    /// SimLib (ldi_rsntr3_model.yaml paths.simlib)
    public static var simlib: URL {
        URL(fileURLWithPath: (cfg3["paths"] as! [String: Any])["simlib"] as! String)
    }

    static func int(_ d: [String: Any], _ k: String) -> Int { d[k] as! Int }
    static func num(_ x: Any?) -> Double {
        if let i = x as? Int { return Double(i) }
        return x as! Double
    }
    static var cases: [String] { cfg["cases"] as! [String] }
    static var nAll: Int { int(cfg, "n") + int(cfg, "skip") }
    static var skip: Int { int(cfg, "skip") }
    static var start: [String: Any] { cfg["start"] as! [String: Any] }
    static var limitDb: Double { num(cfg["limit_db"]) }
    static func b24Spur(_ name: String) -> Double { num((cfg["b24_spur"] as! [String: Any])[name]) }
    /// Python str(float) of a YAML number (b24 in the texts): 10.8 -> "10.8"
    static func pyStr(_ x: Any?) -> String {
        if let i = x as? Int { return String(i) }
        return "\(x as! Double)"
    }

    // MARK: - Text

    /// Python string.Template(tmpl).substitute(dct): $name, ${name}, $$; a missing key is an error.
    public static func setTmplt(_ tmpl: String, _ dct: [String: String]) -> String {
        var out = ""
        let c = Array(tmpl)
        var i = 0
        let isStart: (Character) -> Bool = { $0 == "_" || ($0.isASCII && $0.isLetter) }
        let isBody: (Character) -> Bool = { $0 == "_" || ($0.isASCII && ($0.isLetter || $0.isNumber)) }
        while i < c.count {
            guard c[i] == "$" else { out.append(c[i]); i += 1; continue }
            guard i + 1 < c.count else { preconditionFailure("invalid placeholder at end of template") }
            if c[i + 1] == "$" { out.append("$"); i += 2; continue }
            var name = ""
            if c[i + 1] == "{" {
                var j = i + 2
                while j < c.count && c[j] != "}" { name.append(c[j]); j += 1 }
                i = j + 1
            } else {
                guard isStart(c[i + 1]) else { preconditionFailure("invalid placeholder in template: \(tmpl)") }
                var j = i + 1
                while j < c.count && isBody(c[j]) { name.append(c[j]); j += 1 }
                i = j
            }
            guard let v = dct[name] else { preconditionFailure("KeyError: \(name)") }
            out += v
        }
        return out
    }

    /// f'{s:14s}'
    static func pad(_ s: String, _ w: Int) -> String {
        s.count >= w ? s : s + String(repeating: " ", count: w - s.count)
    }
    static func fmt(_ f: String, _ x: Double) -> String { String(format: f, x) }

    // MARK: - Arithmetic of the cell

    static let M24 = (1 << 24) - 1

    /// wrap x to b-bit two's complement
    @inline(__always) public static func sx(_ x: Int, _ b: Int) -> Int {
        ((x + (1 << (b - 1))) & ((1 << b) - 1)) - (1 << (b - 1))
    }

    /// KM_COEFF_GEN6's table D[j] = j*K, 24-bit
    public static func table(_ K: Int) -> [Int] { (0..<16).map { sx($0 * K, 24) } }

    /// The 24-bit-SIG multiplier KM_CS_MULT4 with g guard bits: 5 nibble rows D[nibble i] * 2^g floored by
    /// 20 - 4i bits, the top row D[SIG[22:20]] * 2^g, minus D[8] * 2^g when SIG[23] = 1; mod 2^(24 + g), signed.
    @inline(__always) public static func mult24(_ e: [Int], _ x: Int, _ g: Int) -> Int {
        let s = x & M24
        var v = 0
        for i in 0..<5 { v += (e[(s >> (4 * i)) & 15] << g) >> (20 - 4 * i) }
        v += e[(s >> 20) & 7] << g
        if s >> 23 != 0 { v -= e[8] << g }
        return sx(v, 24 + g)
    }

    /// LDI_RSNTR4's datapath (g = 4 is the cell). State V, W in units of 1/16 output unit. XR, XQ are registered:
    /// each is recorded before the period's update. Returns XR, XQ and the number of wraps.
    public static func v2g(_ K4: Int, _ C: Int, _ n: Int, _ V0: Int, _ W0: Int, _ g: Int)
        -> (XR: [Int], XQ: [Int], wraps: Int) {
        let ek = table(K4), ec = table(C)
        var XR = [Int](repeating: 0, count: n), XQ = [Int](repeating: 0, count: n)
        var V = V0, W = W0, xr = 0, xq = 0, wr = 0
        for i in 0..<n {
            XR[i] = xr; XQ[i] = xq
            let a = (mult24(ek, -V - 1, g) >> g) + W; let W2 = sx(a, 24); if a != W2 { wr += 1 }
            xr = (W2 + W) >> 1
            xq = sx(mult24(ec, V, g) >> (g - 1), 24)
            let b = (mult24(ek, W2, g) >> g) + V; let V2 = sx(b, 24); if b != V2 { wr += 1 }
            V = V2; W = W2
        }
        return (XR, XQ, wr)
    }

    // MARK: - Coefficients

    static func pyRound(_ x: Double) -> Int { Int(x.rounded(.toNearestOrEven)) }

    /// ldi_rsntr3_model.coefficients: KCOEF, KFRAC, CCOEF, CFRAC, F of a case of ldi_rsntr3_model.yaml
    public static func coefficients(_ cs: [String: Any]) -> (K: Int, KF: Int, C: Int, CF: Int, F: Double) {
        var K = 0, KF = 0
        var F = 0.0
        let loopDither = cs["loop_dither"] as? Bool ?? false
        if let kc = cs["kcoef"] as? Int {
            K = kc; KF = 0
            F = 2 * asin(Double(K) / pow(2, 20)) / (2 * Double.pi)
        } else if let grid = cs["grid"] as? [Int] {
            F = Double(grid[0]) / pow(2, Double(grid[1]))
            let k = 2 * sin(Double.pi * F)
            let K28 = pyRound(k * pow(2, 27))
            (K, KF) = loopDither ? (K28 >> 8, K28 & 255) : (pyRound(k * pow(2, 19)), 0)
        } else if let k28 = cs["k28"] as? Int {
            (K, KF) = (k28 >> 8, k28 & 255)
            F = asin(Double(k28) / pow(2, 28)) / Double.pi
        } else {
            F = num(cs["F"])
            let k = 2 * sin(Double.pi * F)
            if loopDither {
                let K28 = pyRound(k * pow(2, 27)); (K, KF) = (K28 >> 8, K28 & 255)
            } else {
                (K, KF) = (pyRound(k * pow(2, 19)), 0)
            }
        }
        let kUsed = Double(K * 256 + KF) / pow(2, 27)
        let c = (1 - kUsed * kUsed / 4).squareRoot()
        var C = 0, CF = 0
        if cs["gain_dither"] as? Bool ?? false {
            let C28 = pyRound(c * pow(2, 27)); (C, CF) = (C28 >> 8, C28 & 255)
        } else {
            (C, CF) = (pyRound(c * pow(2, 19)), 0)
        }
        return (K, KF, C, CF, F)
    }

    static func case3(_ name: String) -> [String: Any] {
        for c in cfg3["cases"] as! [[String: Any]] where c["name"] as? String == name { return c }
        preconditionFailure("case \(name) not in ldi_rsntr3_model.yaml")
    }

    /// ldi_reference_bbit.coef: a B-bit loop coefficient of a named case
    public static func refCoef(_ name: String, _ B: Int) -> Int {
        if name.hasPrefix("p") {
            return pyRound(2 * sin(Double.pi / Double(Int(name.dropFirst())!)) * pow(2, Double(B - 1)))
        }
        let c = coefficients(case3(name))
        return pyRound(Double(c.K * 256 + c.KF) / pow(2, Double(28 - B)))
    }

    /// K4 = round(k 2^20) of a case (as in mult() and f4())
    public static func k4(_ name: String) -> Int {
        name.hasPrefix("p") ? pyRound(2 * sin(Double.pi / Double(Int(name.dropFirst())!)) * pow(2, 20))
                            : pyRound(Double(refCoef(name, 28)) / 128)
    }

    /// C = round(sqrt(1 - k^2/4) 2^19), k = K4/2^20
    public static func cOf(_ K4: Int) -> Int {
        let k = Double(K4) / pow(2, 20)
        return pyRound((1 - k * k / 4).squareRoot() * pow(2, 19))
    }

    // MARK: - The reference: every operation B bits wide (ldi_reference_bbit.run)

    /// ldi_reference_bbit.py NS, SKIP (constants there; equal to n, skip of ldi_rsntr4_model.yaml)
    public static let refNS = 262080, refSkip = 2

    public static func refRun(_ K: Int, _ B: Int) -> (XR: [Int], XQ: [Int], wraps: Int) {
        let F = B - 20, h = B - 1
        let C = pyRound((1 - pow(Double(K) / pow(2, Double(h)), 2) / 4).squareRoot() * pow(2, Double(h)))
        let st = cfg3["start"] as! [String: Any]
        var v = int(st, "v1") << F, w = int(st, "w") << F
        let n = refNS + refSkip
        var XR = [Int](repeating: 0, count: n), XQ = [Int](repeating: 0, count: n)
        var xr = 0, xq = 0, wr = 0
        for i in 0..<n {
            XR[i] = xr; XQ[i] = xq
            let a = w - ((K * v) >> h); let w2 = sx(a, B); if a != w2 { wr += 1 }
            xr = ((w + w2) >> 1) >> F
            xq = ((C * v) >> h) >> F
            let b = v + ((K * w2) >> h); let v2 = sx(b, B); if b != v2 { wr += 1 }
            v = v2; w = w2
        }
        return (Array(XR[refSkip...]), Array(XQ[refSkip...]), wr)
    }

    // MARK: - Runs (the Python program's modes)

    /// floor(Y/16) of the samples after skip, as Doubles for measure
    static func trunc20(_ Y: [Int]) -> [Double] { Y[skip...].map { Double($0 >> 4) } }

    /// --mult: the multiplier check, then v2g at every g of guard_bits for every case (text grow)
    public static func mult() {
        var rng = SplitMix64(seed: 3)
        for _ in 0..<20000 {    // with many guard bits, mult24 = the exact floor
            let K = Int(rng.next() % UInt64(34951)) + 1                       // randrange(1, 2**19 // 15 * 15 // 15)
            let x = Int(rng.next() % UInt64(1 << 24)) - (1 << 23)              // randrange(-2**23, 2**23)
            precondition(mult24(table(K), x, 24) >> 24 == (K * x) >> 20, "mult24(g = 24) is not the floor: K \(K) x \(x)")
        }
        for g in cfg["guard_bits"] as! [Int] {
            for name in cases {
                let K4 = k4(name), C = cOf(K4)
                let k = Double(K4) / pow(2, 20), F0 = asin(k / 2) / Double.pi
                let r = v2g(K4, C, nAll, int(start, "v1") * 16, int(start, "w") * 16, g)
                var d = measure(trunc20(r.XR), trunc20(r.XQ), F0)
                d["case"] = pad(name, 14); d["g"] = String(g); d["W"] = String(24 + g); d["wr"] = String(r.wraps)
                d["b24"] = pyStr((cfg["b24_spur"] as! [String: Any])[name])
                print(setTmplt(texts["grow"]!, d))
            }
        }
    }

    /// --sweep: g = sweep.g against B = 24 at sweep.count periods per cycle P, log-spaced p_min..p_max
    public static func sweep() {
        let sw = cfg["sweep"] as! [String: Any]
        let g = int(sw, "g"), count = int(sw, "count")
        let pMin = num(sw["p_min"]), pMax = num(sw["p_max"])
        var diffs: [Double] = []
        for i in 0..<count {
            let P = pMin * pow(pMax / pMin, Double(i) / Double(count - 1))
            let K4 = pyRound(2 * sin(Double.pi / P) * pow(2, 20)), K24 = pyRound(2 * sin(Double.pi / P) * pow(2, 23))
            precondition(0 < K4 && K4 < 1 << 19 && 15 * K4 < 1 << 23)
            let k = Double(K4) / pow(2, 20), C = cOf(K4)
            let r = v2g(K4, C, nAll, int(start, "v1") * 16, int(start, "w") * 16, g)
            let mg = measure(trunc20(r.XR), trunc20(r.XQ), asin(k / 2) / Double.pi)
            let b = refRun(K24, 24)
            let mb = measure(b.XR.map(Double.init), b.XQ.map(Double.init), asin(Double(K24) / pow(2, 24)) / Double.pi)
            let d = Double(mg["spur"]!)! - Double(mb["spur"]!)!; diffs.append(d)
            print(setTmplt(texts["srow"]!, ["P": fmt("%7.2f", P), "g": String(g), "K4": String(K4), "K24": String(K24),
                                            "wr": String(r.wraps + b.wraps), "sg": mg["spur"]!, "sb": mb["spur"]!,
                                            "d": fmt("%+.1f", d), "ok": d <= limitDb ? "pass" : "FAIL",
                                            "rg": mg["tot"]!, "rb": mb["tot"]!]))
        }
        print(setTmplt(texts["ssum"]!, ["g": String(g), "mean": fmt("%+.1f", diffs.reduce(0, +) / Double(diffs.count)),
                                        "worst": fmt("%+.1f", diffs.max()!),
                                        "npass": String(diffs.filter { $0 <= limitDb }.count), "n": String(diffs.count)]))
    }

    /// Default run: v2g of the cell (g = 4) for every case; XR, XQ after skip written to outDir/<case>_V2G4_X.txt
    /// (two columns, as Python's np.savetxt fmt='%d'), and a grow line per case.
    public static func runCases(outDir: URL, g: Int = 4) {
        try? FileManager.default.createDirectory(at: outDir, withIntermediateDirectories: true)
        for name in cases {
            let K4 = k4(name), C = cOf(K4)
            let k = Double(K4) / pow(2, 20), F0 = asin(k / 2) / Double.pi
            let r = v2g(K4, C, nAll, int(start, "v1") * 16, int(start, "w") * 16, g)
            let lines = (skip..<nAll).map { "\(r.XR[$0]) \(r.XQ[$0])" }.joined(separator: "\n") + "\n"
            try? lines.write(to: outDir.appendingPathComponent("\(name)_V2G\(g)_X.txt"), atomically: true, encoding: .utf8)
            var d = measure(trunc20(r.XR), trunc20(r.XQ), F0)
            d["case"] = pad(name, 14); d["g"] = String(g); d["W"] = String(24 + g); d["wr"] = String(r.wraps)
            d["b24"] = pyStr((cfg["b24_spur"] as! [String: Any])[name])
            print(setTmplt(texts["grow"]!, d))
        }
    }
}

/// A seeded generator for mult()'s random check (Python's Mersenne Twister is not reproduced: the check holds
/// for any (K, x), so only the number of samples, 20,000, is kept).
public struct SplitMix64 {
    var state: UInt64
    public init(seed: UInt64) { state = seed }
    public mutating func next() -> UInt64 {
        state &+= 0x9E37_79B9_7F4A_7C15
        var z = state
        z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
        z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
        return z ^ (z >> 31)
    }
}
