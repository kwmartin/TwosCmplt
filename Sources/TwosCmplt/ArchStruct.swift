// ArchStruct.swift: the high-level (architecture) simulation of a SimLib structural cell YAML, a line-by-line port of
// CarrySave lib/arch_netlist.py `Struct` (use_models = True): its netlist reader (cellPins, declare, bits/item/concat,
// connect), its built-in models (MODELS, SEQ, CLEAR, ALOAD, CLOCK; the same two's complement operations, designer
// 2026-12-05: "match the python operations as closely as possible") and its clocked simulation (step, run_cycles).
// Python keeps each net as one integer read and written bit by bit through the pins' bit references; here a net is a
// run of bits in one flat array (nets reach 384 bits, e.g. KC[15:0][23:0]); model pins are at most 32 bits and are
// passed to the models as Int, as in Python. Function and variable names follow the Python ones.
import Foundation
import Yams

public final class ArchStruct {
    public typealias Bits = [UInt8]

    // ---- arch_netlist.py lines 173-176, 294-297 ----
    /// The cell library: the environment variable TWOSCMLTPLIB_STD28, else std28_lib beside this package (a DigRepo
    /// copy), else the designer's. The Julia and Rust ports use the same rule.
    static let std28: URL = {
        if let e = ProcessInfo.processInfo.environment["TWOSCMLTPLIB_STD28"], !e.isEmpty { return URL(fileURLWithPath: e) }
        var beside = URL(fileURLWithPath: #filePath)
        for _ in 0..<4 { beside.deleteLastPathComponent() }     // ArchStruct.swift, TwosCmplt, Sources, the package
        beside.appendPathComponent("std28_lib")
        if FileManager.default.fileExists(atPath: beside.path) { return beside }
        return URL(fileURLWithPath: "/home/martin/.xschem/verilogParse/lib/std28_lib")
    }()
    static let SUPPLY = "VDD,VSS"
    static let SEQ: Set<String> = ["dx", "dr", "regs", "reg", "jk", "der", "ter", "tdr", "rg", "ler", "rec"]
    static let CLEAR: [String: String] = ["dr": "R", "der": "R", "ter": "R", "tdr": "R", "rg": "INIT", "reg": "INIT", "jk": "R"]
    static let ALOAD: [String: (String, String)] = ["dx": ("INIT", "D0"), "regs": ("INIT", "SET_"), "ler": ("R", "D")]
    static let CLOCK: [String: String] = ["ler": "CLK", "dx": "CLK", "dr": "CLK", "regs": "CLK", "reg": "CLK", "jk": "CLK",
                                          "der": "CP", "ter": "CP", "tdr": "CP", "rg": "CLK", "rec": "CLK"]
    nonisolated(unsafe) static var cache: [String: ArchStruct] = [:]

    // ---- YAML helpers ----
    static func dict(_ x: Any?) -> [String: Any] {
        if let d = x as? [String: Any] { return d }
        if let d = x as? [AnyHashable: Any] { var r: [String: Any] = [:]; for (k, v) in d { r["\(k.base)"] = v }; return r }
        return [:]
    }
    static func str(_ x: Any?) -> String { if let s = x as? String { return s }; return x.map { "\($0)" } ?? "" }
    static func truthy(_ x: Any?) -> Bool { if let b = x as? Bool { return b }; if let i = x as? Int { return i != 0 }; return x != nil }

    // ---- regular expressions (re.match: anchored at the start; fullmatch: ^...$) ----
    static func rx(_ p: String) -> NSRegularExpression { try! NSRegularExpression(pattern: p) }
    static func match(_ r: NSRegularExpression, _ s: String) -> [String?]? {
        let ns = s as NSString
        guard let m = r.firstMatch(in: s, options: [.anchored], range: NSRange(location: 0, length: ns.length)) else { return nil }
        return (0..<m.numberOfRanges).map { m.range(at: $0).location == NSNotFound ? nil : ns.substring(with: m.range(at: $0)) }
    }
    static func findall(_ r: NSRegularExpression, _ s: String) -> [[String]] {
        let ns = s as NSString
        return r.matches(in: s, range: NSRange(location: 0, length: ns.length)).map { m in
            (1..<m.numberOfRanges).map { m.range(at: $0).location == NSNotFound ? "" : ns.substring(with: m.range(at: $0)) } }
    }
    static let PINRE = rx(#"^([A-Za-z_]\w*?)((?:\[\d+(?::\d+)?\](?:_?\[\d+(?::\d+)?\])*)?)$"#)
    static let IDXRE = rx(#"\[(\d+)(?::(\d+))?\]"#)
    static let SYMRE = rx(#"B 5 (\S+) (\S+) (\S+) (\S+) \{(.*)\}"#)
    static let KVRE = rx(#"(\w+)=(\S+)"#)
    static let FIRSTNAME = rx(#"\s*\{?\s*(\w+)"#)
    static let NET2D = rx(#"^\s*(\w+)\[(\d+):(\d+)\]\[(\d+):(\d+)\]\s*$"#)
    static let PART = rx(#"^([A-Za-z_]\w*)(?:\[(\d+)(?::(\d+))?\])?$"#)
    static let INSTRE = rx(#"^(\w+)\[(\d+):(\d+)\]$"#)
    static let ARITH = rx(#"(\d+)\+(\d+)"#)

    /// tokens(s): TOK = \s*(\d+'b[01]+|\d+|[A-Za-z_]\w*|[{}\[\],:])
    static func tokens(_ s0: String) -> [String] {
        let s = Array(s0.trimmingCharacters(in: .whitespacesAndNewlines).unicodeScalars)
        var out: [String] = [], p = 0
        func isW(_ c: Unicode.Scalar) -> Bool { CharacterSet.alphanumerics.contains(c) || c == "_" }
        func isD(_ c: Unicode.Scalar) -> Bool { c >= "0" && c <= "9" }
        while p < s.count {
            while p < s.count && CharacterSet.whitespacesAndNewlines.contains(s[p]) { p += 1 }
            guard p < s.count else { break }
            let c = s[p], st = p
            if isD(c) {
                while p < s.count && isD(s[p]) { p += 1 }
                if p + 2 < s.count + 0 && s[p] == "'" && s[p + 1] == "b" && (s[p + 2] == "0" || s[p + 2] == "1") {
                    p += 2; while p < s.count && (s[p] == "0" || s[p] == "1") { p += 1 }
                }
            } else if (c >= "A" && c <= "Z") || (c >= "a" && c <= "z") || c == "_" {
                while p < s.count && isW(s[p]) { p += 1 }
            } else if "{}[],:".unicodeScalars.contains(c) {
                p += 1
            } else { preconditionFailure("bad expression \(s0) at \(p)") }
            out.append(String(String.UnicodeScalarView(s[st..<p])))
        }
        return out
    }

    // ---- parse_sym, pinkey ----
    static func parseSym(_ url: URL) -> [(name: String, dir: String)] {
        guard let text = try? String(contentsOf: url, encoding: .utf8) else { preconditionFailure("cannot read \(url.path)") }
        var pins: [(String, String, Int)] = []
        for ln in text.split(separator: "\n", omittingEmptySubsequences: false) {
            guard let m = match(SYMRE, String(ln)) else { continue }
            var pr: [String: String] = [:]
            for kv in findall(KVRE, m[5]!) { pr[kv[0]] = kv[1] }
            pins.append((pr["name"]!, pr["dir"]!, Int(pr["sim_pinnumber"] ?? "0") ?? 0))
        }
        return pins.enumerated().sorted { ($0.element.2, $0.offset) < ($1.element.2, $1.offset) }.map { ($0.element.0, $0.element.1) }
    }
    static func pinkey(_ name: String) -> (String, Int) {
        if name == SUPPLY { return (SUPPLY, 0) }
        if name.contains(",") { return (name, name.filter { $0 == "," }.count + 1) }
        guard let m = match(PINRE, name) else { preconditionFailure("pin name \(name)") }
        let base = m[1]!, idx = findall(IDXRE, m[2] ?? "")
        if idx.isEmpty { return (base, 1) }
        if idx.count == 1 { let hi = Int(idx[0][0])!, lo = Int(idx[0][1]) ?? hi; return (base, hi - lo + 1) }
        let a = Int(idx[0][0])!, b = idx[0][1], hi = Int(idx[1][0])!, lo = Int(idx[1][1]) ?? hi
        if b.isEmpty { return ("\(base)[\(a)]", hi - lo + 1) }
        return (base, (a - Int(b)! + 1) * (hi - lo + 1))
    }

    // ---- the models (arch_netlist.py lines 211-297), compiled (designer 2026-12-05: as little computer time as
    // possible): each instance gets its model kind and the positions of the pins the model reads (input roles) and
    // writes (output roles), resolved once before the simulation. The two's complement operations are Python's,
    // expression for expression (`model`, `seqOut`, `seqNext`).
    typealias P = [String: Int]
    enum K: String, CaseIterable { case xor3, maj3, xor2, buf, inv, tilo, tihi, dtct_zero, mux, reg, jk, xnor2, nand2, nor2, se2diff, dbuf, der, ter, tdr, rg,
                     rec, dx, ler, dr, regs, csa_a3, csa_a2s1, csa_a2s1e, cla, inc, lut }
    static let INROLES = ["A", "B", "C", "ENBL", "E", "IN", "D", "S", "SL", "INIT", "D0", "R", "SET_", "IN_", "K", "J", "T",
                          "L", "CI", "INC", "BS", "LI", "DP", "DN"]
    static let rA = 0, rB = 1, rC = 2, rENBL = 3, rE = 4, rIN = 5, rD = 6, rS = 7, rSL = 8, rINIT = 9, rD0 = 10, rR = 11,
               rSET = 12, rIN_ = 13, rK = 14, rJ = 15, rT = 16, rL = 17, rCI = 18, rINC = 19, rBS = 20, rLI = 21, rDP = 22, rDN = 23
    static let OUTROLES = ["OUT", "O", "SUM", "CRY", "S", "CO", "G", "P", "QP", "QN", "OUTP", "OUTN", "DAT_BS", "DATA", "PN", "ZERO", "OP", "ON"]
    static let oOUT = 0, oO = 1, oSUM = 2, oCRY = 3, oS = 4, oCO = 5, oG = 6, oP = 7, oQP = 8, oQN = 9, oOUTP = 10,
               oOUTN = 11, oDAT = 12, oDATA = 13, oPN = 14, oZERO = 15, oOP = 16, oON = 17
    /// The output roles each model gives (Python: the keys of its result dict).
    static func gives(_ k: K) -> Set<Int> {
        switch k {
        case .xor3, .maj3, .xor2, .buf, .inv, .tilo, .tihi, .xnor2, .nand2, .nor2: return [oOUT]
        case .dtct_zero: return [oZERO]
        case .mux: return [oOUT, oO]
        case .reg, .rg: return [oQP]
        case .jk, .der, .ter, .tdr, .dx, .ler, .dr, .regs: return [oQP, oQN]
        case .dbuf: return [oQP, oQN, oOP, oON]
        case .se2diff: return [oOUTP, oOUTN]
        case .rec: return [oDAT, oDATA]
        case .csa_a3, .csa_a2s1, .csa_a2s1e: return [oSUM, oCRY]
        case .cla: return [oS, oCO, oG, oP]
        case .inc: return [oS, oCO, oPN]
        case .lut: return Set(0..<OUTROLES.count)     // the outputs its table names (checked in compile)
        }
    }
    static let NONE = Int.min                      // a key absent from Python's dict

    /// The compiled form of an instance that the stepping code reads: plain values only, no arrays or objects, so
    /// reading it costs no reference counting (part 4, designer 2026-12-05). Pin runs are in `rr` (pin j, instance
    /// index i at inBase + j * n + i); small integer lists are in `tab`.
    struct IC {
        var kind: K = .buf, isSub = false, n = 0, key0 = 0, nIn = 0, nOut = 0
        var inBase = 0, outBase = 0, subInBase = 0, subOutBase = 0     // indices into rr
        var riBase = 0, orBase = 0, dIdxBase = 0, flagBase = 0, lutBase = 0         // indices into tab (flags: 1 main clock, 2 mid clock)
        var clk = -1, clr = -1, ld = -1, ldVal = -1, dOff = 0
        var wA = 0, wQP = 0, wIN_ = 0, wOut = 0, muxOut = 0
    }
    /// One pin chunk: its runs rt[start ..< start + count], its constant-1 bits (below 64) and, for whole-net copies,
    /// its constant-1 bit positions oneTab[oneStart ..< oneStart + oneCount].
    struct RR { var start = 0, count = 0, ones: UInt64 = 0, oneStart = 0, oneCount = 0 }

    /// MODELS[model](p, w) (lines 212-268): writes o[role] for the roles the model gives; p = the instance's input
    /// pin values in self.pv (in its inPins order).
    @inline(__always) func model(_ c: IC, _ o: UnsafeMutablePointer<Int>) {
        let pv = self.pv!, ri = tab + c.riBase
        @inline(__always) func p(_ r: Int) -> Int { pv[ri[r]] }                              // p['X']
        @inline(__always) func pd(_ r: Int, _ d: Int) -> Int { ri[r] >= 0 ? pv[ri[r]] : d }  // p.get('X', d)
        switch c.kind {
        case .xor3: o[Self.oOUT] = p(Self.rA) ^ p(Self.rB) ^ p(Self.rC)
        case .maj3: o[Self.oOUT] = (p(Self.rA) & p(Self.rB)) | (p(Self.rA) & p(Self.rC)) | (p(Self.rB) & p(Self.rC))
        case .xor2: o[Self.oOUT] = p(Self.rA) ^ p(Self.rB)
        case .buf: o[Self.oOUT] = p(Self.rIN)
        case .inv: o[Self.oOUT] = ~p(Self.rIN) & 1
        case .tilo: o[Self.oOUT] = 0
        case .tihi: o[Self.oOUT] = 1
        case .dtct_zero: o[Self.oZERO] = p(Self.rD) == 0 ? 1 : 0   // KM_DTCT_ZERO: ZERO = 1 when D == 0
        case .mux:                                                 // _mux
            let sel = ri[Self.rS] >= 0 ? p(Self.rS) : p(Self.rSL)
            if ri[Self.rD] >= 0 { o[c.muxOut] = (p(Self.rD) >> (sel * c.wOut)) & ((1 << c.wOut) - 1) }
            else { o[c.muxOut] = pv[tab[c.dIdxBase + sel]] }
        case .reg, .rg: o[Self.oQP] = p(Self.rD)
        case .jk, .ter, .tdr: o[Self.oQP] = 0; o[Self.oQN] = 1
        case .dbuf: o[Self.oQP] = p(Self.rDP); o[Self.oQN] = p(Self.rDN); o[Self.oOP] = p(Self.rDP); o[Self.oON] = p(Self.rDN)   // DG_DIFF_BFR
        case .xnor2: o[Self.oOUT] = ~(p(Self.rA) ^ p(Self.rB)) & 1
        case .nand2: o[Self.oOUT] = ~(p(Self.rA) & p(Self.rB)) & 1
        case .nor2: o[Self.oOUT] = ~(p(Self.rA) | p(Self.rB)) & 1
        case .se2diff:
            let e = pd(Self.rENBL, pd(Self.rE, 1))
            o[Self.oOUTP] = e != 0 ? p(Self.rIN) : 0; o[Self.oOUTN] = e != 0 ? (~p(Self.rIN) & 1) : 1
        case .der, .dx, .ler, .dr: o[Self.oQP] = p(Self.rD); o[Self.oQN] = ~p(Self.rD) & 1
        case .rec: let b = pd(Self.rBS, 0); o[Self.oDAT] = b; o[Self.oDATA] = b   // a recorder without state: true (with it: seqOut, seqNext)
        case .regs: o[Self.oQP] = p(Self.rIN_); o[Self.oQN] = ~p(Self.rIN_) & ((1 << c.wIN_) - 1)
        case .csa_a3, .csa_a2s1, .csa_a2s1e:                      // _csa(p, w, inv, cin, enbl)
            let n = c.wA, m = (1 << n) - 1
            let a = p(Self.rA), b = p(Self.rB); var cc = p(Self.rC)
            if c.kind == .csa_a2s1e { cc = ~(cc & (p(Self.rENBL) != 0 ? m : 0)) & m }
            else if c.kind == .csa_a2s1 { cc = ~cc & m }
            var s = a ^ b ^ cc
            s |= ((s >> (n - 1)) & 1) << n                         // SUM[n]: buffered copy of SUM[n-1] (sign)
            o[Self.oSUM] = s; o[Self.oCRY] = (((a & b) | (a & cc) | (b & cc)) << 1) | (c.kind == .csa_a3 ? 0 : 1)
        case .cla:                                                 // _cla
            let n = c.wA, m = (1 << n) - 1
            let t = p(Self.rA) + p(Self.rB)
            o[Self.oG] = t >> n; o[Self.oP] = (p(Self.rA) | p(Self.rB)) == m ? 1 : 0
            o[Self.oS] = (t + p(Self.rCI)) & m; o[Self.oCO] = (t + p(Self.rCI)) >> n
        case .inc:                                                 // _inc
            let n = c.wA, m = (1 << n) - 1, a = p(Self.rA)
            let t = a + (ri[Self.rCI] >= 0 ? p(Self.rCI) : pd(Self.rINC, 0))
            o[Self.oS] = t & m; o[Self.oCO] = t >> n; o[Self.oPN] = a != m ? 1 : 0
        case .lut:                                                 // _lut: tab = [nIn, inPins positions..., nOut, (role, table)...]
            let L = tab + c.lutBase, ni = L[0]
            var idx = 0
            for j in 0..<ni { idx |= pv[L[1 + j]] << j }
            for k in 0..<L[1 + ni] { o[L[2 + ni + 2 * k]] = (L[3 + ni + 2 * k] >> idx) & 1 }
        }
    }
    /// SEQ[model][0] (lines 277-292): the outputs from the stored value.
    @inline(__always) func seqOut(_ c: IC, _ st: Int, _ o: UnsafeMutablePointer<Int>) {
        if c.kind == .rec { o[Self.oDAT] = st; o[Self.oDATA] = st; return }   // recorder: the bus stored at the clock edge
        o[Self.oQP] = st
        o[Self.oQN] = c.kind == .regs ? ~st & ((1 << c.wQP) - 1) : ~st & 1
    }
    /// SEQ[model][1]: the value loaded at the clock edge; p = the instance's input pin values (inPins order).
    @inline(__always) func seqNext(_ c: IC, _ p: UnsafePointer<Int>, _ st: Int) -> Int {
        let ri = tab + c.riBase
        @inline(__always) func g(_ r: Int) -> Int { ri[r] >= 0 ? p[ri[r]] : 0 }
        switch c.kind {
        case .dx: return g(Self.rINIT) != 0 ? g(Self.rD0) : g(Self.rD)
        case .dr, .der: return g(Self.rR) != 0 ? 0 : g(Self.rD)
        case .regs: return g(Self.rINIT) != 0 ? g(Self.rSET) : g(Self.rIN_)
        case .reg, .rg: return g(Self.rINIT) != 0 ? 0 : g(Self.rD)
        case .rec: return g(Self.rBS)
        case .jk: return g(Self.rR) != 0 ? 0 : (st != 0 ? (~g(Self.rK) & 1) : g(Self.rJ))
        case .ter: return g(Self.rR) != 0 ? 0 : st ^ g(Self.rT)
        case .tdr: return g(Self.rR) != 0 ? 0 : (g(Self.rL) != 0 ? g(ri[Self.rLI] >= 0 ? Self.rLI : Self.rD) : st ^ g(Self.rT))   // DG_TDR_6X2
        case .ler: return (g(Self.rR) != 0 || g(Self.rL) != 0) ? g(Self.rD) : st
        default: preconditionFailure("\(c.kind) is not sequential")
        }
    }

    // ---- bit runs: a pin's bits as runs of consecutive net bits, read and written a word at a time ----
    struct Run {
        let src: Int, dst: Int, len: Int, m: UInt64         // m: the mask of len bits
        init(src: Int, dst: Int, len: Int) { self.src = src; self.dst = dst; self.len = len; m = ArchStruct.mask(len) }
    }
    struct Runs { var r: [Run] = []; var ones: UInt64 = 0; var oneBits: [Int] = [] }
    /// pairs (source bit, or -1 / -2 for a constant 0 / 1; destination position), in destination order
    static func mkRuns(_ pairs: [(Int, Int)]) -> Runs {
        var out = Runs(); var cur: (Int, Int, Int)? = nil
        for (s, d) in pairs {
            if s < 0 { if s == -2 { if d < 64 { out.ones |= 1 << UInt64(d) }; out.oneBits.append(d) }; continue }
            if let c = cur, c.0 + c.2 == s, c.1 + c.2 == d, c.2 < 64 { cur = (c.0, c.1, c.2 + 1) }
            else { if let c = cur { out.r.append(Run(src: c.0, dst: c.1, len: c.2)) }; cur = (s, d, 1) }
        }
        if let c = cur { out.r.append(Run(src: c.0, dst: c.1, len: c.2)) }
        return out
    }
    @inline(__always) static func mask(_ len: Int) -> UInt64 { len >= 64 ? ~0 : (1 << UInt64(len)) - 1 }
    @inline(__always) static func extract(_ v: UnsafePointer<UInt64>, _ pos: Int, _ len: Int) -> UInt64 {
        let w = pos >> 6, sh = pos & 63
        var x = v[w] >> UInt64(sh)
        if sh + len > 64 { x |= v[w + 1] << UInt64(64 - sh) }
        return x & mask(len)
    }
    @inline(__always) static func deposit(_ v: UnsafeMutablePointer<UInt64>, _ pos: Int, _ len: Int, _ bits: UInt64) {
        let w = pos >> 6, sh = pos & 63, m = mask(len), b = bits & m
        v[w] = (v[w] & ~(m << UInt64(sh))) | (b << UInt64(sh))
        if sh + len > 64 { let hi = UInt64(64 - sh); v[w + 1] = (v[w + 1] & ~(m >> hi)) | (b >> hi) }
    }
    @inline(__always) static func get(_ v: UnsafePointer<UInt64>, _ rs: Runs) -> Int {
        var x = rs.ones
        for r in rs.r { x |= extract(v, r.src, r.len) << UInt64(r.dst) }
        return Int(truncatingIfNeeded: x)
    }
    @inline(__always) static func put(_ v: UnsafeMutablePointer<UInt64>, _ rs: Runs, _ val: Int) {
        let x = UInt64(truncatingIfNeeded: val)
        for r in rs.r { deposit(v, r.src, r.len, x >> UInt64(r.dst)) }
    }
    @inline(__always) static func copy(_ src: UnsafePointer<UInt64>, _ dst: UnsafeMutablePointer<UInt64>, _ rs: Runs) {
        for r in rs.r { deposit(dst, r.dst, r.len, extract(src, r.src, r.len)) }
        for b in rs.oneBits { dst[b >> 6] |= 1 << UInt64(b & 63) }
    }

    // ---- an instance (Python `it`), with its compiled form ----
    final class Inst {
        let name: String, cell: String, n: Int, lo: Int
        let model: String?, hasFile: Bool, state: Bool
        let pins: [String: (w: Int, dir: String)]
        var con: [String: [[Int]]] = [:]           // pin -> chunk per instance index -> bit refs (LSB first)
        var inPins: [String] = [], outPins: [String] = []
        var w: P = [:]
        var sub: ArchStruct? = nil
        var key0 = 0                               // first key of this instance (seq keys or sub keys)
        // compiled
        var kind: K = .buf
        var isSub = false                          // evaluated by stepping its sub-cell file
        var ri = [Int](repeating: -1, count: ArchStruct.INROLES.count)   // input role -> position in inPins (-1: no such pin)
        var lutTab: [Int] = []                     // lut: [nIn, inPins positions (cell's inputs order)..., nOut, (role, table)...]
        var outRole: [Int] = []                    // per out pin: its output role
        var inRuns: [[Runs]] = [], outRuns: [[Runs]] = []   // [pin][instance index]
        var subIn: [Runs] = [], subOut: [Runs] = []         // per instance index: parent bits <-> sub-cell bits
        var wA = 0, wQP = 0, wIN_ = 0, wOut = 0, muxOut = 0
        var dIdx: [Int] = []                       // mux with one pin per entry: D[k] -> position in inPins
        var clk = -1, clr = -1, ld = -1, ldVal = -1 // positions in inPins of the clock, clear, async-load pins
        var clkMain: [Bool] = [], clkMid: [Bool] = []
        var dOff = 0                               // first dprev slot of this instance
        init(name: String, cell: String, n: Int, lo: Int, model: String?, hasFile: Bool, state: Bool,
             pins: [String: (w: Int, dir: String)]) {
            self.name = name; self.cell = cell; self.n = n; self.lo = lo; self.model = model
            self.hasFile = hasFile; self.state = state; self.pins = pins
            for (k, x) in pins { w[k] = x.w }
        }
    }

    /// The state between periods (Python's `state` / `nxt` dict): register values by seq key (NONE = absent),
    /// cprev/dprev for registers on derived clocks, sub-cell states by sub key.
    public final class SState {
        var st: [Int], cprev: [Int], dprev: [Int], dhas: [Bool], subs: [SState?]
        init(_ nSeq: Int, _ nSub: Int, _ nD: Int) {
            st = Array(repeating: ArchStruct.NONE, count: nSeq); cprev = st
            dprev = Array(repeating: 0, count: nD); dhas = Array(repeating: false, count: nSeq)
            subs = Array(repeating: nil, count: nSub)
        }
        func reset() {
            for k in st.indices { st[k] = ArchStruct.NONE; cprev[k] = ArchStruct.NONE; dhas[k] = false }
            for k in dprev.indices { dprev[k] = 0 }
            for k in subs.indices { subs[k] = nil }
        }
        var isEmpty: Bool {
            st.allSatisfy { $0 == ArchStruct.NONE } && cprev.allSatisfy { $0 == ArchStruct.NONE }
                && dhas.allSatisfy { !$0 } && subs.allSatisfy { $0 == nil }
        }
        /// equal contents (the sub-cell result cache keeps one object per distinct state)
        func same(_ o: SState) -> Bool {
            if self === o { return true }
            guard st == o.st, cprev == o.cprev, dhas == o.dhas, dprev == o.dprev, subs.count == o.subs.count else { return false }
            for k in subs.indices {
                switch (subs[k], o.subs[k]) {
                case (nil, nil): continue
                case let (a?, b?): if !a.same(b) { return false }
                default: return false
                }
            }
            return true
        }
    }
    /// One remembered call of a sub-cell: its inputs and state, and the outputs and next state they give.
    final class Slot {
        var valid = false, used = 0
        var state: SState? = nil, nxt: SState? = nil
        let inw: UnsafeMutablePointer<UInt64>, outw: UnsafeMutablePointer<UInt64>
        init(_ nw: Int) {
            inw = .allocate(capacity: nw); inw.initialize(repeating: 0, count: nw)
            outw = .allocate(capacity: nw); outw.initialize(repeating: 0, count: nw)
        }
    }
    nonisolated(unsafe) public static var nEval = 0, nSubCalls = 0, nSubHits = 0
    nonisolated(unsafe) public static var useCache = true

    public let path: URL
    let y: [String: Any]
    public let name: String
    let useModels: Bool
    public var width: [String: Int] = [:]
    var dims: [String: (Int, Int)] = [:]
    public var inputs: [String] = [], outputs: [String] = []
    var cellsY: [String: [String: Any]] = [:]
    var cells: [String: [String: (w: Int, dir: String)]] = [:]
    var netOff: [String: Int] = [:], netNames: [String] = [], netOfBit: [Int] = [], nbits = 0
    var driver: [Int: String] = [:]                // bit -> driver ("" = an input: None in Python)
    var stateBits: Set<Int> = []
    var late: [(String, String, [Int])] = []
    var bufin: [Int: [Int]] = [:]
    var insts: [Inst] = []
    var mainclk: Set<String> = [], midclk: Set<String> = []
    var seqs: [Int] = [], moore: [Int] = [], comb: [Int] = []
    var nSeq = 0, nSub = 0

    public static func get(_ url: URL, useModels: Bool = true) -> ArchStruct {
        let f = url.standardizedFileURL.resolvingSymlinksInPath()
        let key = "\(f.path)|\(useModels)"
        if let s = cache[key] { return s }
        let s = ArchStruct(f, useModels: useModels); cache[key] = s; return s
    }

    init(_ path: URL, useModels: Bool) {
        self.path = path; self.useModels = useModels
        guard let text = try? String(contentsOf: path, encoding: .utf8), let any = try? Yams.load(yaml: text) else {
            preconditionFailure("cannot read YAML \(path.path)")
        }
        y = Self.dict(any)
        name = Self.str(Self.dict(y["block"])["name"])
        let ios = (y["inputs"] as? [Any] ?? []) + (y["outputs"] as? [Any] ?? [])
        for io0 in ios {
            let io = Self.dict(io0), nm = Self.str(io["name"])
            if let wl = io["width"] as? [Any] {
                let d = (wl[0] as! Int, wl[1] as! Int); dims[nm] = d; width[nm] = d.0 * d.1
            } else { width[nm] = io["width"] as! Int }
        }
        inputs = (y["inputs"] as? [Any] ?? []).map { Self.str(Self.dict($0)["name"]) }
        outputs = (y["outputs"] as? [Any] ?? []).map { Self.str(Self.dict($0)["name"]) }
        for (c, d) in Self.dict(y["cells"]) { cellsY[c] = Self.dict(d) }
        for (c, d) in cellsY { cells[c] = cellPins(c, d) }
        declare()
        insts = (y["instances"] as? [Any] ?? []).map { connect(Self.dict($0)) }
        if inputs.contains("CLK") { mainclk = ["CLK"] }
        else if inputs.contains("CP") {                 // clocked by a differential pair: CP is its CLK, CN the complement
            mainclk = ["CP"]
            if inputs.contains("CN") { midclk = ["CN"] }
        }
        for _ in 0..<4 {
            for it in insts {
                let m = it.model
                let src: (String, String)? = m == "buf" ? ("IN", "OUT") : m == "se2diff" ? ("IN", "OUTP") : m == "dbuf" ? ("DP", it.con["QP"] != nil ? "QP" : "OP") : nil
                if let src, let ci = it.con[src.0], mainclk.contains(netName(ci[0][0])) {
                    for ch in it.con[src.1]! { mainclk.insert(netName(ch[0])) }
                }
                let inv: (String, String)? = m == "se2diff" ? ("IN", "OUTN") : m == "inv" ? ("IN", "OUT") : m == "dbuf" ? ("DP", it.con["QN"] != nil ? "QN" : "ON") : nil
                if let inv, let ci = it.con[inv.0], mainclk.contains(netName(ci[0][0])) {
                    for ch in it.con[inv.1]! { midclk.insert(netName(ch[0])) }
                }
            }
        }
        for (nm, pin, refs) in late {
            if let r = refs.first(where: { driver[$0] == nil }) { preconditionFailure("\(name): \(nm).\(pin): \(bitName(r)) never driven") }
        }
        for o in outputs {
            let miss = (0..<width[o]!).filter { driver[netOff[o]! + $0] == nil }
            if !miss.isEmpty { preconditionFailure("\(name): output \(o) bits \(miss) not driven") }
        }
        // the classes of step() (Python builds them at each step; they depend only on the netlist)
        for (k, it) in insts.enumerated() {
            let inSeq = it.model.map { Self.SEQ.contains($0) } ?? false
            if it.state && it.hasFile && !(useModels && inSeq) { moore.append(k); it.key0 = nSub; nSub += it.n }
            else if inSeq && it.state { seqs.append(k); it.key0 = nSeq; nSeq += it.n }
            if it.state && (it.hasFile || inSeq) { continue }
            comb.append(k)
            if it.hasFile && !(useModels && it.model != nil) { it.key0 = nSub; nSub += it.n }
        }
        compile()
    }

    func netName(_ r: Int) -> String { r < 0 ? "1" : netNames[netOfBit[r]] }
    func bitName(_ r: Int) -> String { r < 0 ? "'\(r == -2 ? 1 : 0)" : "\(netName(r))[\(r - netOff[netName(r)]!)]" }

    // ---- cells ----
    func cellPins(_ c: String, _ d: [String: Any]) -> [String: (w: Int, dir: String)] {
        if let sym = d["sym"] as? String, FileManager.default.fileExists(atPath: Self.std28.appendingPathComponent(sym).path) {
            var pins: [String: (w: Int, dir: String)] = [:]
            for p in Self.parseSym(Self.std28.appendingPathComponent(sym)) {
                let (k, wd) = Self.pinkey(p.name)
                if k != Self.SUPPLY { pins[k] = (wd, p.dir) }
            }
            return pins
        }
        if d["file"] != nil {
            let s = sub(c)
            var pins: [String: (w: Int, dir: String)] = [:]
            for i in s.inputs { pins[i] = (s.width[i]!, "in") }
            for o in s.outputs { pins[o] = (s.width[o]!, "out") }
            return pins
        }
        preconditionFailure("\(c): needs an existing sym or a file")
    }
    func sub(_ c: String) -> ArchStruct {
        let f = URL(fileURLWithPath: Self.str(cellsY[c]!["file"]), relativeTo: path.deletingLastPathComponent())
        return Self.get(f.absoluteURL, useModels: useModels)
    }

    // ---- nets: widths from the output connections, then drivers ----
    func declare() {
        for b0 in y["instances"] as? [Any] ?? [] {
            let b = Self.dict(b0), cell = Self.str(b["cell"])
            for (pin, e0) in Self.dict(b["pins"]) {
                let e = Self.str(e0)
                guard let pd = cells[cell]![pin] else { preconditionFailure("\(Self.str(b["name"])): no pin \(pin) on \(cell)") }
                if pd.dir != "out" { continue }
                if let m = Self.match(Self.FIRSTNAME, e), dims[m[1]!] != nil { continue }
                if let m2 = Self.match(Self.NET2D, e) {
                    if inputs.contains(m2[1]!) { preconditionFailure("\(Self.str(b["name"])).\(pin) drives the input \(m2[1]!)") }
                    dims[m2[1]!] = (Int(m2[2]!)! + 1, Int(m2[4]!)! + 1)
                    width[m2[1]!] = dims[m2[1]!]!.0 * dims[m2[1]!]!.1
                    continue
                }
                let stripped = e.trimmingCharacters(in: CharacterSet(charactersIn: "{} "))
                let parts = stripped.components(separatedBy: ",").map { $0.trimmingCharacters(in: .whitespaces) }
                for part in parts {
                    guard let m = Self.match(Self.PART, part) else { preconditionFailure("\(Self.str(b["name"])).\(pin): output \(e) must be nets or slices") }
                    let wd = m[2] != nil ? Int(m[2]!)! + 1 : (parts.count == 1 ? pd.w : 1)
                    if inputs.contains(m[1]!) { preconditionFailure("\(Self.str(b["name"])).\(pin) drives the input \(m[1]!)") }
                    width[m[1]!] = max(width[m[1]!] ?? 0, wd)
                }
            }
        }
        // net layout: one run of bits per net
        netNames = width.keys.sorted()
        for (k, nm) in netNames.enumerated() {
            netOff[nm] = nbits; nbits += width[nm]!
            netOfBit += Array(repeating: k, count: width[nm]!)
        }
        for i in inputs { for k in 0..<width[i]! { driver[netOff[i]! + k] = "" } }
        for b0 in y["instances"] as? [Any] ?? [] {
            let b = Self.dict(b0), cell = Self.str(b["cell"])
            if !Self.truthy(cellsY[cell]!["state"]) { continue }
            for (pin, e0) in Self.dict(b["pins"]) where cells[cell]![pin]!.dir == "out" {
                for r in bits(Self.str(e0)) { driver[r] = "state \(Self.str(b["name"]))"; stateBits.insert(r) }
            }
        }
    }

    func bits(_ s: String) -> [Int] {
        let t = Self.tokens(s); let (r, p) = item(t, 0)
        if p != t.count { preconditionFailure("trailing tokens in \(s)") }
        return r
    }
    func item(_ t: [String], _ p0: Int) -> ([Int], Int) {
        var p = p0
        if t[p].allSatisfy(\.isNumber) && p + 1 < t.count && t[p + 1] == "{" {
            let n = Int(t[p])!; let (r, q) = concat(t, p + 1)
            return (Array([[Int]](repeating: r, count: n).joined()), q)
        }
        if t[p] == "{" { return concat(t, p) }
        if t[p].contains("'b") {
            let parts = t[p].components(separatedBy: "'b"), n = Int(parts[0])!
            let v = String(repeating: "0", count: max(0, n - parts[1].count)) + parts[1]
            return (v.reversed().map { $0 == "1" ? -2 : -1 }, p + 1)
        }
        let name = t[p]; p += 1
        guard let wn = width[name] else { preconditionFailure("\(self.name): net \(name) not driven") }
        var idx: [(Int, Int)] = []
        while p < t.count && t[p] == "[" {
            let a = Int(t[p + 1])!; var b = a; p += 2
            if t[p] == ":" { b = Int(t[p + 1])!; p += 2 }
            precondition(t[p] == "]"); p += 1; idx.append((a, b))
        }
        let off = netOff[name]!
        if let (n, w) = dims[name] {                  // 2-D: [k] or [a:b], then optional [hi:lo]
            let ab: (Int, Int), hl: (Int, Int)
            if idx.isEmpty { ab = (n - 1, 0); hl = (w - 1, 0) }
            else { let l = idx + [(w - 1, 0)]; ab = l[0]; hl = l[1] }
            var r: [Int] = []
            for k in ab.1...ab.0 { for j in hl.1...hl.0 { r.append(off + k * w + j) } }
            return (r, p)
        }
        let (hi, lo) = idx.first ?? (wn - 1, 0)
        if !(0 <= lo && lo <= hi && hi < wn) { preconditionFailure("\(self.name): \(name)[\(hi):\(lo)] out of range") }
        return ((lo...hi).map { off + $0 }, p)
    }
    func concat(_ t: [String], _ p0: Int) -> ([Int], Int) {
        precondition(t[p0] == "{"); var p = p0 + 1; var parts: [[Int]] = []
        while true {
            let (r, q) = item(t, p); parts.append(r); p = q
            if t[p] == "," { p += 1; continue }
            precondition(t[p] == "}"); return (Array(parts.reversed().joined()), p + 1)
        }
    }

    // ---- instances ----
    func connect(_ b: [String: Any]) -> Inst {
        let bname = Self.str(b["name"]), cell = Self.str(b["cell"])
        var lo = 0, n = 1
        if let m = Self.match(Self.INSTRE, bname) { lo = Int(m[3]!)!; n = Int(m[2]!)! - lo + 1 }
        let pins = cells[cell]!, cy = cellsY[cell]!
        let bp = Self.dict(b["pins"])
        if Set(bp.keys) != Set(pins.keys) { preconditionFailure("\(bname): pins \(bp.keys.sorted()) != cell \(cell) pins \(pins.keys.sorted())") }
        let it = Inst(name: bname, cell: cell, n: n, lo: lo, model: cy["model"] as? String, hasFile: cy["file"] != nil,
                      state: Self.truthy(cy["state"]), pins: pins)
        for pin in bp.keys.sorted() {
            let e = Self.str(bp[pin]), (wd, d) = pins[pin]!
            var chunks: [[Int]], refs: [Int]
            if e.contains("${i}") {                   // per-instance template: ${i} = instance index
                chunks = (0..<n).map { i in
                    bits(Self.arithSub(e.replacingOccurrences(of: "${i}", with: String(lo + i))))
                }
                refs = Array(chunks.joined())
                if chunks.contains(where: { $0.count != wd }) {
                    preconditionFailure("\(bname).\(pin): template gives \(chunks[0].count) bits for a \(wd)-bit pin")
                }
            } else {
                refs = bits(e)
                if refs.count != wd && refs.count != n * wd { preconditionFailure("\(bname).\(pin): \(refs.count) bits for a \(wd)-bit pin x \(n)") }
                chunks = refs.count == wd ? Array(repeating: refs, count: n) : (0..<n).map { Array(refs[($0 * wd)..<(($0 + 1) * wd)]) }
            }
            if d == "in" && !it.state {
                for r in refs where r >= 0 && driver[r] == nil { preconditionFailure("\(bname).\(pin): \(bitName(r)) used before it is driven") }
            } else if d == "in" {                     // a register's input may be driven later in the list
                late.append((bname, pin, refs.filter { $0 >= 0 }))
            }
            it.con[pin] = chunks
        }
        for pin in bp.keys.sorted() where pins[pin]!.dir == "out" {
            for (i, ch) in it.con[pin]!.enumerated() {
                for (k, r) in ch.enumerated() {
                    let par = it.model == "buf" && bufin[r] == it.con["IN"]![i]
                    if stateBits.contains(r) && driver[r] == "state \(bname)" {
                    } else if par {                   // parallel identical buffers (more drive): allowed
                        continue
                    } else if (driver[r] != nil && driver[r] != "") || inputs.contains(netName(r)) {
                        preconditionFailure("\(bname).\(pin): \(bitName(r)) driven twice")
                    }
                    driver[r] = "\(bname) \(i + lo) \(pin) \(k)"
                    if it.model == "buf" { bufin[r] = it.con["IN"]![i] }
                }
            }
        }
        it.inPins = it.con.keys.filter { pins[$0]!.dir == "in" }.sorted()
        it.outPins = it.con.keys.filter { pins[$0]!.dir == "out" }.sorted()
        if it.hasFile { it.sub = sub(cell) }
        return it
    }
    /// ARITH.sub: every non-overlapping a+b, left to right, replaced by its sum in one pass (3+16 -> 19)
    static func arithSub(_ s: String) -> String {
        let ns = NSMutableString(string: s)
        for m in ARITH.matches(in: s, range: NSRange(location: 0, length: (s as NSString).length)).reversed() {
            let v = Int((s as NSString).substring(with: m.range(at: 1)))! + Int((s as NSString).substring(with: m.range(at: 2)))!
            ns.replaceCharacters(in: m.range, with: String(v))
        }
        return ns as String
    }

    // ---- compile: every name lookup done once, before the simulation starts ----
    var nwords = 0, nD = 0, mids: [Int] = []
    var v: UnsafeMutablePointer<UInt64>! = nil      // the nets of the current evaluation, 64 bits a word
    var inb: UnsafeMutablePointer<UInt64>! = nil    // this call's inputs (Python's v after v.clear(); v.update(inputs))
    var pv: UnsafeMutablePointer<Int>! = nil        // input pin values of the instance being evaluated
    var ov: UnsafeMutablePointer<Int>! = nil        // model outputs by output role
    var st: UnsafeMutablePointer<Int>! = nil, forced: UnsafeMutablePointer<Int>! = nil, cprev: UnsafeMutablePointer<Int>! = nil
    var dprev: UnsafeMutablePointer<Int>! = nil, dhas: UnsafeMutablePointer<Bool>! = nil, loaded: UnsafeMutablePointer<Bool>! = nil
    var subst: [SState?] = []
    var subBuf: [UnsafeMutablePointer<UInt64>] = [], slots: [[Slot]] = [], tick = 0
    var subU: UnsafeMutablePointer<Unmanaged<ArchStruct>>! = nil, bufU: UnsafeMutablePointer<UnsafeMutablePointer<UInt64>>! = nil
    /// a remembered sub-cell call in plain memory (callSub): state and next state held by manual retain/release
    struct SlotM {
        var valid = false, used = 0
        var state: Unmanaged<SState>? = nil, nxt: Unmanaged<SState>? = nil
        let inw: UnsafeMutablePointer<UInt64>, outw: UnsafeMutablePointer<UInt64>
    }
    var slotM: UnsafeMutablePointer<SlotM>! = nil, nwU: UnsafeMutablePointer<Int>! = nil
    var busy = false

    func compile() {
        nwords = (nbits + 63) / 64 + 1
        var maxIn = 1
        for it in insts {
            maxIn = max(maxIn, it.inPins.count)
            for (j, pin) in it.inPins.enumerated() { if let r = Self.INROLES.firstIndex(of: pin) { it.ri[r] = j } }
            it.wA = it.w["A"] ?? 0; it.wQP = it.w["QP"] ?? 0; it.wIN_ = it.w["IN_"] ?? 0
            let runs = { (pin: String) -> [Runs] in
                (0..<it.n).map { i in Self.mkRuns(it.con[pin]![i].enumerated().map { ($0.element, $0.offset) }) } }
            it.isSub = it.hasFile && !(useModels && it.model != nil)
            if it.isSub {                         // pins to and from the sub-cell's own nets (_split / _join)
                let s = it.sub!
                for i in 0..<it.n {
                    var pin: [(Int, Int)] = []
                    for k in it.inPins {
                        let refs = it.con[k]![i]
                        if k.contains(",") {
                            let names = k.components(separatedBy: ",")
                            for (q, nm) in names.enumerated() where s.inputs.contains(nm) {
                                let b = names.count - 1 - q
                                pin.append((b < refs.count ? refs[b] : -1, s.netOff[nm]!))
                            }
                        } else if s.inputs.contains(k) {
                            for j in 0..<min(refs.count, s.width[k]!) { pin.append((refs[j], s.netOff[k]! + j)) }
                        }
                    }
                    it.subIn.append(Self.mkRuns(pin.sorted { $0.1 < $1.1 }))
                    var pout: [(Int, Int)] = []
                    for k in it.outPins {
                        let ch = it.con[k]![i]
                        if k.contains(",") {
                            let names = k.components(separatedBy: ",")
                            for (j, r) in ch.enumerated() where j < names.count && r >= 0 {
                                pout.append((s.netOff[names[names.count - 1 - j]]!, r))
                            }
                        } else {
                            guard let o = s.netOff[k] else { preconditionFailure("\(it.name): \(s.name) has no net \(k)") }
                            for (j, r) in ch.enumerated() where j < s.width[k]! && r >= 0 { pout.append((o + j, r)) }
                        }
                    }
                    // runs over the sub-cell's bits (src) -> the parent's bits (dst), in parent order
                    it.subOut.append(Self.mkRuns(pout.sorted { $0.1 < $1.1 }))
                }
                continue
            }
            it.inRuns = it.inPins.map { it.pins[$0]!.w <= 64 ? runs($0) : [] }
            it.outRuns = it.outPins.map { runs($0) }
            guard let m = it.model, let k = K(rawValue: m) else { preconditionFailure("\(it.name): no model \(it.model ?? "")") }
            it.kind = k
            let gives = Self.gives(k)
            if k == .mux {
                let out = it.w["OUT"] != nil ? "OUT" : "O"
                it.muxOut = out == "OUT" ? Self.oOUT : Self.oO; it.wOut = it.w[out]!
                if it.ri[Self.rD] < 0 {
                    var q = 0
                    while let j = it.inPins.firstIndex(of: "D[\(q)]") { it.dIdx.append(j); q += 1 }
                }
            }
            if k == .lut {                        // the cell's `inputs` order and `table` (arch_netlist.py _lut)
                let cy = cellsY[it.cell]!
                let ins = (cy["inputs"] as? [Any] ?? []).map { Self.str($0) }
                let tbl = Self.dict(cy["table"])
                it.lutTab = [ins.count] + ins.map { nm in
                    guard let j = it.inPins.firstIndex(of: nm) else { preconditionFailure("\(it.name): lut input \(nm) is not a pin") }
                    return j
                }
                it.lutTab.append(it.outPins.count)
                for pin in it.outPins {
                    guard let r = Self.OUTROLES.firstIndex(of: pin), let t = tbl[pin] else {
                        preconditionFailure("\(it.name): lut has no table for output \(pin)")
                    }
                    it.lutTab += [r, (t as? Int) ?? Int(Self.str(t))!]
                }
            }
            it.outRole = it.outPins.map { pin in
                guard let r = Self.OUTROLES.firstIndex(of: pin), gives.contains(r) else {
                    preconditionFailure("\(it.name): model \(m) gives no \(pin)")
                }
                return r
            }
            if Self.SEQ.contains(m) && it.state {
                let ckPin = Self.CLOCK[m] ?? "CLK"
                it.clk = it.inPins.firstIndex(of: ckPin) ?? -1
                if it.con[ckPin] != nil && it.clk < 0 { preconditionFailure("\(it.name): clock pin \(ckPin) is not an input") }
                it.clr = Self.CLEAR[m].flatMap { it.inPins.firstIndex(of: $0) } ?? -1
                if let (a, b) = Self.ALOAD[m] { it.ld = it.inPins.firstIndex(of: a) ?? -1; it.ldVal = it.inPins.firstIndex(of: b) ?? -1 }
                for i in 0..<it.n {
                    let nm = it.clk >= 0 ? netName(it.con[ckPin]![i][0]) : ""
                    it.clkMain.append(mainclk.contains(nm)); it.clkMid.append(midclk.contains(nm))
                }
                it.dOff = nD; nD += it.n * it.inPins.count
            }
        }
        mids = seqs.filter { insts[$0].clk >= 0 && insts[$0].clkMid[0] }
        func buf<T>(_ n: Int, _ x: T) -> UnsafeMutablePointer<T> {
            let p = UnsafeMutablePointer<T>.allocate(capacity: max(n, 1)); p.initialize(repeating: x, count: max(n, 1)); return p
        }
        v = buf(nwords, 0); inb = buf(nwords, 0); pv = buf(maxIn, 0); ov = buf(Self.OUTROLES.count, 0)
        st = buf(nSeq, 0); forced = buf(nSeq, 0); cprev = buf(nSeq, 0)
        dprev = buf(nD, 0); dhas = buf(nSeq, false); loaded = buf(nSeq, false)
        subst = Array(repeating: nil, count: nSub)
        var subOf = Array<ArchStruct?>(repeating: nil, count: nSub)
        for it in insts where it.isSub || moore.contains(where: { insts[$0] === it }) {
            for i in 0..<it.n { subOf[it.key0 + i] = it.sub }
        }
        subBuf = subOf.map { buf($0!.nwords, UInt64(0)) }
        slots = subOf.map { s in (0..<4).map { _ in Slot(s!.nwords) } }
        // the same, unmanaged (the arrays above keep them alive): read in callSub without reference counting
        subU = .allocate(capacity: max(nSub, 1)); bufU = .allocate(capacity: max(nSub, 1))
        slotM = .allocate(capacity: max(4 * nSub, 1)); nwU = .allocate(capacity: max(nSub, 1))
        for k in 0..<nSub {
            (subU + k).initialize(to: .passUnretained(subOf[k]!)); (bufU + k).initialize(to: subBuf[k])
            (nwU + k).initialize(to: subOf[k]!.nwords)
            for q in 0..<4 { (slotM + 4 * k + q).initialize(to: SlotM(inw: slots[k][q].inw, outw: slots[k][q].outw)) }
        }
        flatten()
        if let g = Self.generated[name] {
            if g.fp == fingerprint() { genId = g.id }
            else if useModels { FileHandle.standardError.write(Data("ArchStruct \(name): its generated code was made from another netlist (changed, or another file with the same cell name); interpreting. Regenerate: CarrySave vy lib/swift_struct.py gen YML\n".utf8)) }
        }
    }

    // ---- the flat tables (part 4): built once from the Inst objects at the end of compile() ----
    var rt: UnsafeMutablePointer<Run>! = nil, oneTab: UnsafeMutablePointer<Int>! = nil
    var rr: UnsafeMutablePointer<RR>! = nil, tab: UnsafeMutablePointer<Int>! = nil, ic: UnsafeMutablePointer<IC>! = nil
    var nRR = 0, nTab = 0
    /// states no longer needed, for reuse (a state is reused only if nothing else still refers to it)
    var pool: [SState] = []
    func newState() -> SState {
        while var x = pool.popLast() { if isKnownUniquelyReferenced(&x) { x.reset(); return x } }
        return SState(nSeq, nSub, nD)
    }
    nonisolated(unsafe) static let usePool = ProcessInfo.processInfo.environment["ARCH_NOPOOL"] == nil
    @inline(__always) func recycle(_ x: SState) { if Self.usePool && pool.count < 64 { pool.append(x) } }
    /// the generated register checks of settle and the end-of-settle record (ArchStructCodegen.swift)
    /// the generated evaluate of this cell (ArchStructCodegen.swift), when its fingerprint matches the tables
    var genId = -1                                  // number of this cell in ArchStructGen.swift (-1: none)
    nonisolated(unsafe) public static var useGen = ProcessInfo.processInfo.environment["ARCH_NOGEN"] == nil

    func flatten() {
        var rtA: [Run] = [], onA: [Int] = [], rrA: [RR] = [], tabA: [Int] = [], icA: [IC] = []
        func add(_ r: Runs) {
            rrA.append(RR(start: rtA.count, count: r.r.count, ones: r.ones, oneStart: onA.count, oneCount: r.oneBits.count))
            rtA += r.r; onA += r.oneBits
        }
        for it in insts {
            var c = IC()
            c.kind = it.kind; c.isSub = it.isSub; c.n = it.n; c.key0 = it.key0; c.nIn = it.inRuns.count; c.nOut = it.outRuns.count
            c.riBase = tabA.count; tabA += it.ri
            c.orBase = tabA.count; tabA += it.outRole
            c.dIdxBase = tabA.count; tabA += it.dIdx
            c.lutBase = tabA.count; tabA += it.lutTab
            c.flagBase = tabA.count
            for i in 0..<it.n {
                tabA.append(i < it.clkMain.count ? (it.clkMain[i] ? 1 : 0) | (it.clkMid[i] ? 2 : 0) : 0)
            }
            c.clk = it.clk; c.clr = it.clr; c.ld = it.ld; c.ldVal = it.ldVal; c.dOff = it.dOff
            c.wA = it.wA; c.wQP = it.wQP; c.wIN_ = it.wIN_; c.wOut = it.wOut; c.muxOut = it.muxOut
            c.inBase = rrA.count
            for (j, pr) in it.inRuns.enumerated() {
                precondition(pr.count == it.n, "\(it.name): input pin \(it.inPins[j]) is over 64 bits")
                for r in pr { add(r) }
            }
            c.outBase = rrA.count
            for pr in it.outRuns { for r in pr { add(r) } }
            c.subInBase = rrA.count; for r in it.subIn { add(r) }
            c.subOutBase = rrA.count; for r in it.subOut { add(r) }
            icA.append(c)
        }
        func ptr<T>(_ a: [T], _ z: T) -> UnsafeMutablePointer<T> {
            let p = UnsafeMutablePointer<T>.allocate(capacity: max(a.count, 1)); p.initialize(repeating: z, count: max(a.count, 1))
            if !a.isEmpty { p.update(from: a, count: a.count) }
            return p
        }
        nRR = rrA.count; nTab = tabA.count
        rt = ptr(rtA, Run(src: 0, dst: 0, len: 0)); oneTab = ptr(onA, 0); rr = ptr(rrA, RR()); tab = ptr(tabA, 0); ic = ptr(icA, IC())
    }

    @inline(__always) static func extract(_ v: UnsafePointer<UInt64>, _ pos: Int, _ len: Int, _ m: UInt64) -> UInt64 {
        let w = pos &>> 6, sh = pos & 63
        var x = v[w] &>> UInt64(sh)
        if sh + len > 64 { x |= v[w + 1] &<< UInt64(64 - sh) }
        return x & m
    }
    @inline(__always) static func deposit(_ v: UnsafeMutablePointer<UInt64>, _ pos: Int, _ len: Int, _ m: UInt64, _ bits: UInt64) {
        let w = pos &>> 6, sh = pos & 63, b = bits & m
        v[w] = (v[w] & ~(m &<< UInt64(sh))) | (b &<< UInt64(sh))
        if sh + len > 64 { let hi = UInt64(64 - sh); v[w + 1] = (v[w + 1] & ~(m &>> hi)) | (b &>> hi) }
    }
    /// the value of pin chunk k (rr index) read from the nets v
    @inline(__always) func rget(_ v: UnsafePointer<UInt64>, _ k: Int) -> Int {
        let r = rr[k], rt = self.rt!
        var x = r.ones, q = r.start
        let e = q + r.count
        while q < e { let t = rt[q]; x |= Self.extract(v, t.src, t.len, t.m) &<< UInt64(t.dst); q += 1 }
        return Int(truncatingIfNeeded: x)
    }
    /// writes val into the net bits of pin chunk k
    @inline(__always) func rput(_ v: UnsafeMutablePointer<UInt64>, _ k: Int, _ val: Int) {
        let r = rr[k], rt = self.rt!, x = UInt64(truncatingIfNeeded: val)
        var q = r.start
        let e = q + r.count
        while q < e { let t = rt[q]; Self.deposit(v, t.src, t.len, t.m, x &>> UInt64(t.dst)); q += 1 }
    }
    /// copies the bits of chunk k from src (its run sources) to dst (its run destinations)
    @inline(__always) func rcopy(_ src: UnsafePointer<UInt64>, _ dst: UnsafeMutablePointer<UInt64>, _ k: Int) {
        let r = rr[k], rt = self.rt!
        var q = r.start
        let e = q + r.count
        while q < e { let t = rt[q]; Self.deposit(dst, t.dst, t.len, t.m, Self.extract(src, t.src, t.len, t.m)); q += 1 }
        for z in 0..<r.oneCount { let b = oneTab[r.oneStart + z]; dst[b &>> 6] |= 1 &<< UInt64(b & 63) }
    }
    @inline(__always) func pin(_ v: UnsafePointer<UInt64>, _ c: IC, _ j: Int, _ i: Int) -> Int { rget(v, c.inBase + j * c.n + i) }

    @inline(__always) func loadPins(_ c: IC, _ i: Int) {
        let pv = self.pv!, v = self.v!
        var k = c.inBase + i
        for j in 0..<c.nIn { pv[j] = rget(v, k); k += c.n }
    }
    @inline(__always) func putOuts(_ c: IC, _ i: Int) {
        let ro = tab + c.orBase, ov = self.ov!, v = self.v!
        var k = c.outBase + i
        for j in 0..<c.nOut { rput(v, k, ov[ro[j]]); k += c.n }
    }
    @inline(__always) func cur(_ key: Int) -> Int {   // forced.get(key, st.get(key, 0))
        forced[key] != Self.NONE ? forced[key] : (st[key] != Self.NONE ? st[key] : 0)
    }

    /// sub.step(_split(p), state.get(key, {})) with the sub-cell's result remembered: a sub-cell's step depends only
    /// on its inputs and its state, so the same inputs and the same state give the same outputs and next state.
    func callSub(_ x: Int, _ i: Int, _ key: Int, _ withInputs: Bool, _ s: SState?) -> (UnsafePointer<UInt64>, Unmanaged<SState>) {
        let nw = nwU[key], b = bufU[key]
        b.update(repeating: 0, count: nw)
        if withInputs { rcopy(v, b, ic[x].subInBase + i) }
        Self.nSubCalls += 1; tick += 1
        let sl = slotM + 4 * key
        let sid = s.map { Unmanaged.passUnretained($0).toOpaque() }
        if Self.useCache {
            for z in 0..<4 where sl[z].valid && sl[z].state?.toOpaque() == sid && memcmp(sl[z].inw, b, nw * 8) == 0 {
                Self.nSubHits += 1; sl[z].used = tick; return (UnsafePointer(sl[z].outw), sl[z].nxt!)
            }
        }
        return subU[key]._withUnsafeGuaranteedRef { sub in
            sub.inb.update(from: b, count: nw)
            var nxt = sub.stepCore(s)
            if let s, s.same(nxt) { sub.recycle(nxt); nxt = s }   // one object per distinct state
            var z = 0                                  // the least recently used slot (an empty one first)
            for t in 1..<4 where (sl[t].valid ? 1 : 0, sl[t].used) < (sl[z].valid ? 1 : 0, sl[z].used) { z = t }
            sl[z].inw.update(from: b, count: nw); sl[z].outw.update(from: sub.v, count: nw)
            if let o = sl[z].state { sub.recycle(o.takeUnretainedValue()); o.release() }
            if let o = sl[z].nxt { sub.recycle(o.takeUnretainedValue()); o.release() }
            sl[z].state = s.map { Unmanaged.passRetained($0) }; sl[z].nxt = Unmanaged.passRetained(nxt)
            sl[z].valid = true; sl[z].used = tick
            return (UnsafePointer(sl[z].outw), sl[z].nxt!)
        }
    }

    func evaluate(_ state: SState?) {
        Self.nEval += 1
        let ic = self.ic!, v = self.v!, ov = self.ov!
        v.update(from: inb, count: nwords)
        if Self.useGen && genId >= 0 { Self.genEval(genId, self, v, state); return }
        for s in seqs {
            let c = ic[s]
            for i in 0..<c.n { seqOut(c, cur(c.key0 + i), ov); putOuts(c, i) }
        }
        for s in moore {
            let c = ic[s]
            for i in 0..<c.n { let (r, _) = callSub(s, i, c.key0 + i, false, state?.subs[c.key0 + i]); rcopy(r, v, c.subOutBase + i) }
        }
        for x in comb {
            let c = ic[x]
            if c.isSub {
                for i in 0..<c.n {
                    let key = c.key0 + i
                    let (r, ns) = callSub(x, i, key, true, state?.subs[key]); subst[key] = ns.takeUnretainedValue()
                    rcopy(r, v, c.subOutBase + i)
                }
            } else {
                for i in 0..<c.n { loadPins(c, i); model(c, ov); putOuts(c, i) }
            }
        }
    }

    func settle(_ state: SState?) {
        let ic = self.ic!, v = self.v!, tab = self.tab!
        for k in 0..<nSeq { loaded[k] = false }
        for _ in 0..<8 {
            evaluate(state)
            var changed = false
            if Self.useGen && genId >= 0 { if !Self.genChk(genId, self, v) { break }; continue }
            for s in seqs {
                let c = ic[s]
                for i in 0..<c.n {
                    let key = c.key0 + i, fl = tab[c.flagBase + i]
                    if c.clr >= 0, pin(v, c, c.clr, i) != 0, forced[key] != 0 { forced[key] = 0; changed = true }
                    if c.ld >= 0, pin(v, c, c.ld, i) != 0 {
                        let x = c.ldVal >= 0 ? pin(v, c, c.ldVal, i) : 0
                        if forced[key] != x { forced[key] = x; changed = true }
                    }
                    if c.clk >= 0, fl == 0, !loaded[key], cprev[key] == 1, pin(v, c, c.clk, i) == 0 {
                        // its clock fell since the last evaluation
                        st[key] = seqNext(c, dprev + c.dOff + i * c.nIn, st[key] != Self.NONE ? st[key] : 0)
                        loaded[key] = true; changed = true
                    }
                }
            }
            if !changed { break }
        }
        if Self.useGen && genId >= 0 { Self.genRem(genId, self, v); return }
        for s in seqs {                             // remember clock and input values for the next edge
            let c = ic[s]
            guard c.clk >= 0 else { continue }
            for i in 0..<c.n {
                let key = c.key0 + i, d = dprev + c.dOff + i * c.nIn
                cprev[key] = pin(v, c, c.clk, i)
                for j in 0..<c.nIn { d[j] = pin(v, c, j, i) }
                dhas[key] = true
            }
        }
    }

    /// step (lines 515-635): one clock period from the inputs in self.inb and the state; the nets are left in self.v.
    func stepCore(_ state: SState?) -> SState {
        precondition(!busy, "\(name): step re-entered"); busy = true; defer { busy = false }
        let ic = self.ic!, tab = self.tab!
        for k in 0..<nSeq { st[k] = state?.st[k] ?? Self.NONE; forced[k] = Self.NONE; cprev[k] = Self.NONE; dhas[k] = false }
        for k in 0..<nSub { subst[k] = nil }
        if state == nil || state!.isEmpty {         // power-up: DG_DX_4X2 starts at D0 (KM_REGS* at SET_), others 0
            for s in seqs {
                let c = ic[s], r: Int
                switch c.kind { case .dx: r = Self.rD0; case .regs: r = Self.rSET; case .ler: r = Self.rD; default: continue }
                let j = tab[c.riBase + r]; if j < 0 { continue }
                for i in 0..<c.n { st[c.key0 + i] = pin(inb, c, j, i) }
            }
        }
        if let state {                              // clock and input values at the end of the previous period
            for k in 0..<nSeq { cprev[k] = state.cprev[k]; dhas[k] = state.dhas[k] }
            for k in 0..<nD { dprev[k] = state.dprev[k] }
        }
        settle(state)                               // first half: CLK low, after the falling edge
        if !mids.isEmpty {                          // rising edge of CLK: registers on its complement load
            for s in mids {
                let c = ic[s]
                for i in 0..<c.n {
                    let key = c.key0 + i
                    st[key] = seqNext(c, dprev + c.dOff + i * c.nIn, cur(key))
                }
            }
            settle(state)                           // second half: CLK high
        }
        let nxt = newState()
        for k in 0..<nSub { nxt.subs[k] = subst[k] }
        for s in moore {
            let c = ic[s]
            for i in 0..<c.n { let key = c.key0 + i; nxt.subs[key] = callSub(s, i, key, true, state?.subs[key]).1.takeUnretainedValue() }
        }
        for s in seqs {
            let c = ic[s]
            for i in 0..<c.n {
                let key = c.key0 + i, cv = cur(key), fl = tab[c.flagBase + i]
                if c.clk < 0 || fl & 1 != 0 {
                    loadPins(c, i); nxt.st[key] = seqNext(c, pv, cv)   // CLK domain: loads at the coming falling edge
                } else {
                    nxt.st[key] = cv                     // mid-period or derived clock: already handled this period
                    if fl & 2 == 0 {
                        nxt.cprev[key] = cprev[key]; nxt.dhas[key] = dhas[key]
                        let d0 = c.dOff + i * c.nIn
                        for j in 0..<c.nIn { nxt.dprev[d0 + j] = dprev[d0 + j] }
                    }
                }
            }
        }
        return nxt
    }

    /// run_cycles: one input dict per period (values as Int); onPeriod gets each period's nets (before its edge).
    public func runCycles(_ seq: [[String: Int]], onPeriod: (Int, UnsafePointer<UInt64>) -> Void) {
        var state: SState? = nil
        for (k, inp) in seq.enumerated() {
            inb.update(repeating: 0, count: nwords)
            for nm in inputs { if let x = inp[nm] { Self.deposit(inb, netOff[nm]!, min(width[nm]!, 64), UInt64(truncatingIfNeeded: x)) } }
            let nxt = stepCore(state)
            onPeriod(k, UnsafePointer(v)); if let o = state { recycle(o) }; state = nxt
        }
    }
    public func value(_ r: UnsafePointer<UInt64>, _ net: String) -> Int {          // up to 63 bits
        Int(truncatingIfNeeded: Self.extract(r, netOff[net]!, min(width[net]!, 63)))
    }
    public func signed(_ r: UnsafePointer<UInt64>, _ net: String) -> Int {
        let wd = width[net]!, x = value(r, net)
        return (x >> (wd - 1)) & 1 != 0 ? x - (1 << wd) : x
    }
    public func hex(_ r: UnsafePointer<UInt64>, _ net: String) -> String {          // Python f"{x:x}"
        let o = netOff[net]!, wd = width[net]!
        var digits: [Character] = []
        for q in stride(from: 0, to: wd, by: 4) {
            digits.append(Character(String(Int(Self.extract(r, o + q, min(4, wd - q))), radix: 16)))
        }
        while digits.count > 1 && digits.last == "0" { digits.removeLast() }
        return String(digits.reversed())
    }
}


extension ArchStruct {
    /// `LdiRsntr4 --struct N [--dump FILE]`: LDI_RSNTR4 from its SimLib YAML, as CarrySave
    /// models/ldi_resonator/check_ldi_rsntr4.py runs it (bench period 0 with `init` high, the preamble, then N
    /// periods with the fixed inputs), XR and XQ against v2g. Timing harness: setup and simulation timed apart, a
    /// progress line every 100 periods (stderr), ms per period at the end; per-period results written to
    /// out/ldi_rsntr4/struct_XRXQ.txt. --dump FILE: every top-level net (hex) of each period, for the comparison
    /// with Python's Struct, net by net.
    public static func checkLdi(_ n: Int, dump: String? = nil) -> Int {
        if ProcessInfo.processInfo.environment["ARCH_NOCACHE"] != nil { ArchStruct.useCache = false }
        let t0 = Date()
        let s = ArchStruct.get(LdiRsntr4.simlib.appendingPathComponent("dsp/cmplx/ldi_rsntr4.yml"))
        let tSetup = Date().timeIntervalSince(t0)
        let b = dict(s.y["bench"])
        let fx = dict(b["fixed"]).mapValues { $0 as! Int }
        let pre = (b["preamble"] as? [Any] ?? []).map { dict($0).mapValues { $0 as! Int } }
        let seq = [fx.merging([str(b["init"]): 1]) { $1 }] + pre.map { fx.merging($0) { $1 } } + Array(repeating: fx, count: n)
        let r = LdiRsntr4.v2g(fx["KCOEF"]!, fx["CCOEF"]!, n, LdiRsntr4.sx(fx["O0_ST"]!, 24), LdiRsntr4.sx(fx["O1_ST"]!, 24), 4)
        var got: [(Int, Int)] = [], bad: [Int] = [], dumpText = ""
        let nets = s.width.keys.sorted()
        let t1 = Date()
        s.runCycles(seq) { k, res in
            if dump != nil { dumpText += "period \(k)\n" + nets.map { "\($0)=\(s.hex(res, $0))\n" }.joined() }
            guard k > pre.count else { return }
            let i = got.count
            got.append((s.signed(res, "XR"), s.signed(res, "XQ")))
            if i >= 1 && got[i] != (r.XR[i], r.XQ[i]) { bad.append(i) }
            if (i + 1) % 100 == 0 {
                let el = Date().timeIntervalSince(t1)
                FileHandle.standardError.write(Data(String(format: "period %d of %d, %.1f s, %.3f ms per period, differences %d\n",
                                                           k + 1, seq.count, el, 1000 * el / Double(k + 1), bad.count).utf8))
            }
        }
        let tRun = Date().timeIntervalSince(t1)
        print(String(format: "evaluations per period %.1f (all levels), sub-cell steps %d of which %d from the result cache (%.1f %%)",
                     Double(ArchStruct.nEval) / Double(seq.count), ArchStruct.nSubCalls, ArchStruct.nSubHits,
                     100 * Double(ArchStruct.nSubHits) / Double(max(1, ArchStruct.nSubCalls))))
        let msPer = 1000 * tRun / Double(seq.count)
        let summary = String(format: "periods %d differences %d first %@ wraps %d; setup %.2f s, simulation %.2f s for %d periods = %.3f ms per period",
                             got.count, bad.count, "\(Array(bad.prefix(5)))", r.wraps, tSetup, tRun, seq.count, msPer)
        print("ArchStruct LDI_RSNTR4: " + summary)
        print("first 4 got \(got.prefix(4).map { "(\($0.0), \($0.1))" }.joined(separator: ", "))")
        print("first 4 ref \((0..<min(4, got.count)).map { "(\(r.XR[$0]), \(r.XQ[$0]))" }.joined(separator: ", "))")
        let outDir = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent().appendingPathComponent("out/ldi_rsntr4")
        try? FileManager.default.createDirectory(at: outDir, withIntermediateDirectories: true)
        var txt = "# ArchStruct (Swift port of CarrySave Struct) LDI_RSNTR4 vs v2g, \(ISO8601DateFormatter().string(from: Date()))\n"
            + "# period XR XQ v2g_XR v2g_XQ\n"
        for (i, g) in got.enumerated() { txt += "\(i) \(g.0) \(g.1) \(r.XR[i]) \(r.XQ[i])\n" }
        txt += "# " + summary + "\n"
        try? txt.write(to: outDir.appendingPathComponent("struct_XRXQ.txt"), atomically: true, encoding: .utf8)
        if let dump { try? dumpText.write(toFile: dump, atomically: true, encoding: .utf8) }
        return bad.count
    }
}
