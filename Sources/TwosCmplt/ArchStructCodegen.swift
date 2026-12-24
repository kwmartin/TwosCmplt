// Code generation for ArchStruct (designer 2026-12-05: the high-level simulation with as little computer time as
// possible). For each cell, `evaluate` (one evaluation of all instances, arch_netlist.py Struct.step's inner
// `evaluate`) is written out as straight-line Swift with every bit position, mask, pin role and width as a constant,
// into Sources/TwosCmplt/ArchStructGen.swift. The model expressions are those of ArchStruct.model / seqOut (Python's
// MODELS / SEQ), unchanged. Settling, clock edges, sub-cell steps and the sub-cell result cache stay in ArchStruct.
//
// Each generated function carries the fingerprint of the compiled tables it was made from (rt, rr, tab, ic and the
// evaluation order); ArchStruct uses it only when the fingerprint matches, otherwise it warns and interprets.
// Regenerate with `swift run -c release LdiRsntr4 --struct-gen`, then rebuild. ARCH_NOGEN=1 forces the interpreter.
//
// Written in Swift, not with Python's string.Template and YAML (global rule for generated text files): the compiled
// tables it reads exist only in Swift's ArchStruct; the content itself comes from the SimLib netlist YAML files.
import Foundation

extension ArchStruct {
    typealias GenFn = (ArchStruct, UnsafeMutablePointer<UInt64>, SState?) -> Void
    typealias ChkFn = (ArchStruct, UnsafeMutablePointer<UInt64>) -> Bool
    typealias RemFn = (ArchStruct, UnsafeMutablePointer<UInt64>) -> Void

    /// FNV-1a over the compiled tables and the evaluation order
    func fingerprint() -> UInt64 {
        var h: UInt64 = 0xcbf29ce484222325
        func mix(_ x: Int) { var y = UInt64(bitPattern: Int64(x)); for _ in 0..<8 { h = (h ^ (y & 0xff)) &* 0x100000001b3; y >>= 8 } }
        func mixS(_ s: String) { for b in s.utf8 { h = (h ^ UInt64(b)) &* 0x100000001b3 }; mix(-1) }
        mixS(name)
        for x in seqs { mix(x) }; mix(-2); for x in moore { mix(x) }; mix(-3); for x in comb { mix(x) }; mix(-4)
        for c in UnsafeBufferPointer(start: ic, count: insts.count) {
            mixS(c.kind.rawValue)
            for x in [c.isSub ? 1 : 0, c.n, c.key0, c.nIn, c.nOut, c.inBase, c.outBase, c.subInBase, c.subOutBase, c.riBase,
                      c.orBase, c.dIdxBase, c.flagBase, c.clk, c.clr, c.ld, c.ldVal, c.dOff, c.wA, c.wQP, c.wIN_, c.wOut, c.muxOut] { mix(x) }
        }
        for k in 0..<nRR {
            let r = rr[k]; mix(r.start); mix(r.count); mix(Int(bitPattern: UInt(r.ones))); mix(r.oneStart); mix(r.oneCount)
            for q in r.start..<(r.start + r.count) { mix(rt[q].src); mix(rt[q].dst); mix(rt[q].len) }
        }
        for k in 0..<nTab { mix(tab[k]) }
        return h
    }

    /// every ArchStruct reachable from this one (itself first)
    func allStructs() -> [ArchStruct] {
        var seen = Set<ObjectIdentifier>(), out: [ArchStruct] = []
        func walk(_ s: ArchStruct) {
            guard seen.insert(ObjectIdentifier(s)).inserted else { return }
            out.append(s); for it in s.insts { if let t = it.sub { walk(t) } }
        }
        walk(self); return out
    }

    static func hx(_ x: UInt64) -> String { "0x" + String(x, radix: 16) }

    /// the Swift expression (UInt64) of pin chunk k read from the nets v
    func genRead(_ k: Int) -> String {
        let r = rr[k]
        var terms: [String] = []
        if r.ones != 0 { terms.append("UInt64(\(Self.hx(r.ones)))") }
        for q in r.start..<(r.start + r.count) {
            let t = rt[q], w = t.src >> 6, sh = t.src & 63
            var e = sh == 0 ? "v[\(w)]" : "(v[\(w)] &>> \(sh))"
            if sh + t.len > 64 { e = "(\(e) | (v[\(w + 1)] &<< \(64 - sh)))" }
            e = "(\(e) & \(Self.hx(t.m)))"
            if t.dst > 0 { e = "(\(e) &<< \(t.dst))" }
            terms.append(e)
        }
        return terms.isEmpty ? "0" : terms.joined(separator: " | ")
    }
    /// statements writing x (a UInt64 variable) into the net bits of pin chunk k
    func genWrite(_ k: Int, _ x: String, _ out: inout [String]) {
        let r = rr[k]
        for q in r.start..<(r.start + r.count) {
            let t = rt[q], w = t.src >> 6, sh = t.src & 63
            let bits = t.dst > 0 ? "((\(x) &>> \(t.dst)) & \(Self.hx(t.m)))" : "(\(x) & \(Self.hx(t.m)))"
            out.append("v[\(w)] = (v[\(w)] & \(Self.hx(~(t.m << UInt64(sh))))) | (\(bits) &<< \(sh))")
            if sh + t.len > 64 {
                let hi = 64 - sh
                out.append("v[\(w + 1)] = (v[\(w + 1)] & \(Self.hx(~(t.m >> UInt64(hi))))) | (\(bits) &>> \(hi))")
            }
        }
    }

    /// the statements of one instance index i of instance x, in evaluation order
    func genInst(_ x: Int, _ i: Int, phase: Int, _ out: inout [String]) {
        let c = ic[x], key = c.key0 + i, ri = tab + c.riBase, ro = tab + c.orBase
        var body: [String] = []
        let iname = insts[x].name
        switch phase {
        case 0:                                    // seqs: outputs from the stored value (seqOut, putOuts)
            body.append("let q: Int = s.cur(\(key))")
            for j in 0..<c.nOut {
                let e: String
                switch ro[j] {
                case Self.oQP, Self.oDAT, Self.oDATA: e = "q"
                case Self.oQN: e = c.kind == .regs ? "~q & \((1 << c.wQP) - 1)" : "~q & 1"
                default: preconditionFailure("\(iname): sequential output role \(ro[j])")
                }
                body.append("let o\(j) = UInt64(truncatingIfNeeded: \(e))")
                genWrite(c.outBase + j * c.n + i, "o\(j)", &body)
            }
        case 1:                                    // moore sub-cells: outputs from their state only
            body.append("let (r, _) = s.callSub(\(x), \(i), \(key), false, state?.subs[\(key)])")
            body.append("s.rcopy(r, v, \(c.subOutBase + i))")
        default:
            if c.isSub {                           // a sub-cell stepped from its inputs and state
                body.append("let (r, ns) = s.callSub(\(x), \(i), \(key), true, state?.subs[\(key)])")
                body.append("s.subst[\(key)] = ns.takeUnretainedValue()")
                body.append("s.rcopy(r, v, \(c.subOutBase + i))")
                break
            }
            var loaded = Set<Int>()
            func P(_ r: Int) -> String {           // p['X']: the pin of role r
                let j = ri[r]
                precondition(j >= 0, "\(iname): model \(c.kind) needs pin \(Self.INROLES[r])")
                return pj(j)
            }
            func pj(_ j: Int) -> String {
                if loaded.insert(j).inserted {
                    body.append("let p\(j) = Int(truncatingIfNeeded: \(genRead(c.inBase + j * c.n + i)))")
                }
                return "p\(j)"
            }
            func has(_ r: Int) -> Bool { ri[r] >= 0 }
            var o: [Int: String] = [:]             // output role -> expression (Int)
            switch c.kind {
            case .xor3: o[Self.oOUT] = "\(P(Self.rA)) ^ \(P(Self.rB)) ^ \(P(Self.rC))"
            case .maj3:
                let a = P(Self.rA), b = P(Self.rB), cc = P(Self.rC)
                o[Self.oOUT] = "(\(a) & \(b)) | (\(a) & \(cc)) | (\(b) & \(cc))"
            case .xor2: o[Self.oOUT] = "\(P(Self.rA)) ^ \(P(Self.rB))"
            case .buf: o[Self.oOUT] = P(Self.rIN)
            case .inv: o[Self.oOUT] = "~\(P(Self.rIN)) & 1"
            case .tilo: o[Self.oOUT] = "0"
            case .tihi: o[Self.oOUT] = "1"
            case .dtct_zero: o[Self.oZERO] = "\(P(Self.rD)) == 0 ? 1 : 0"
            case .mux:
                let sel = has(Self.rS) ? P(Self.rS) : P(Self.rSL)
                if has(Self.rD) {
                    o[c.muxOut] = "(\(P(Self.rD)) >> (\(sel) * \(c.wOut))) & \((1 << c.wOut) - 1)"
                } else {
                    let ds = (0..<insts[x].dIdx.count).map { pj(tab[c.dIdxBase + $0]) }
                    body.append("let m: Int")
                    body.append("switch \(sel) {")
                    for (q, d) in ds.enumerated() { body.append("case \(q): m = \(d)") }
                    body.append("default: preconditionFailure(\"\(iname): mux select out of range\")")
                    body.append("}")
                    o[c.muxOut] = "m"
                }
            case .reg, .rg: o[Self.oQP] = P(Self.rD)
            case .jk, .ter, .tdr: o[Self.oQP] = "0"; o[Self.oQN] = "1"
            case .dbuf:
                o[Self.oQP] = P(Self.rDP); o[Self.oQN] = P(Self.rDN); o[Self.oOP] = P(Self.rDP); o[Self.oON] = P(Self.rDN)
            case .xnor2: o[Self.oOUT] = "~(\(P(Self.rA)) ^ \(P(Self.rB))) & 1"
            case .nand2: o[Self.oOUT] = "~(\(P(Self.rA)) & \(P(Self.rB))) & 1"
            case .nor2: o[Self.oOUT] = "~(\(P(Self.rA)) | \(P(Self.rB))) & 1"
            case .se2diff:
                let e = has(Self.rENBL) ? P(Self.rENBL) : (has(Self.rE) ? P(Self.rE) : "1")
                let a = P(Self.rIN)
                o[Self.oOUTP] = "\(e) != 0 ? \(a) : 0"; o[Self.oOUTN] = "\(e) != 0 ? (~\(a) & 1) : 1"
            case .der, .dx, .ler, .dr: let d = P(Self.rD); o[Self.oQP] = d; o[Self.oQN] = "~\(d) & 1"
            case .rec: let b = has(Self.rBS) ? P(Self.rBS) : "0"; o[Self.oDAT] = b; o[Self.oDATA] = b
            case .regs: let d = P(Self.rIN_); o[Self.oQP] = d; o[Self.oQN] = "~\(d) & \((1 << c.wIN_) - 1)"
            case .csa_a3, .csa_a2s1, .csa_a2s1e:   // _csa(p, w, inv, cin, enbl)
                let n = c.wA, m = (1 << n) - 1
                let a = P(Self.rA), b = P(Self.rB), cin = P(Self.rC)
                if c.kind == .csa_a2s1e { body.append("let c = ~(\(cin) & (\(P(Self.rENBL)) != 0 ? \(m) : 0)) & \(m)") }
                else if c.kind == .csa_a2s1 { body.append("let c = ~\(cin) & \(m)") }
                else { body.append("let c = \(cin)") }
                body.append("var su = \(a) ^ \(b) ^ c")
                body.append("su |= ((su >> \(n - 1)) & 1) << \(n)")
                o[Self.oSUM] = "su"
                o[Self.oCRY] = "(((\(a) & \(b)) | (\(a) & c) | (\(b) & c)) << 1) | \(c.kind == .csa_a3 ? 0 : 1)"
            case .cla:                             // _cla
                let n = c.wA, m = (1 << n) - 1, a = P(Self.rA), b = P(Self.rB), ci = P(Self.rCI)
                body.append("let t = \(a) + \(b)")
                o[Self.oG] = "t >> \(n)"; o[Self.oP] = "(\(a) | \(b)) == \(m) ? 1 : 0"
                o[Self.oS] = "(t + \(ci)) & \(m)"; o[Self.oCO] = "(t + \(ci)) >> \(n)"
            case .inc:                             // _inc
                let n = c.wA, m = (1 << n) - 1, a = P(Self.rA)
                let ci = has(Self.rCI) ? P(Self.rCI) : (has(Self.rINC) ? P(Self.rINC) : "0")
                body.append("let t = \(a) + \(ci)")
                o[Self.oS] = "t & \(m)"; o[Self.oCO] = "t >> \(n)"; o[Self.oPN] = "\(a) != \(m) ? 1 : 0"
            case .lut:                             // _lut
                let L = tab + c.lutBase, ni = L[0]
                let idx = (0..<ni).map { j in "(\(pj(L[1 + j])) << \(j))" }.joined(separator: " | ")
                body.append("let ix = \(ni > 0 ? idx : "0")")
                for k in 0..<L[1 + ni] { o[L[2 + ni + 2 * k]] = "(\(L[3 + ni + 2 * k]) >> ix) & 1" }
            }
            for j in 0..<c.nOut {
                guard let e = o[ro[j]] else { preconditionFailure("\(iname): model \(c.kind) gives no role \(ro[j])") }
                body.append("let o\(j) = UInt64(truncatingIfNeeded: \(e))")
                genWrite(c.outBase + j * c.n + i, "o\(j)", &body)
            }
        }
        out.append("do { // \(iname)[\(i)] \(phase == 0 ? "seq" : phase == 1 ? "moore" : c.isSub ? "sub" : c.kind.rawValue)")
        out += body.map { "    " + $0 }
        out.append("}")
    }

    /// Swift source of settle's register checks (async clear, async load, registers on derived clocks: one pass,
    /// returning whether anything changed) and of its end-of-settle record (clock and input values for the next edge)
    func genSettle(_ id: Int) -> String {
        var chk: [String] = [], rem: [String] = []
        func I(_ e: String) -> String { "Int(truncatingIfNeeded: \(e))" }
        for x in seqs {
            let c = ic[x], iname = insts[x].name
            for i in 0..<c.n {
                let key = c.key0 + i, fl = tab[c.flagBase + i], off = c.dOff + i * c.nIn
                func rd(_ j: Int) -> String { genRead(c.inBase + j * c.n + i) }
                var b: [String] = []
                if c.clr >= 0 { b.append("if (\(rd(c.clr))) != 0 && forced[\(key)] != 0 { forced[\(key)] = 0; ch = true }") }
                if c.ld >= 0 {
                    b.append("if (\(rd(c.ld))) != 0 {")
                    b.append("    let x: Int = \(c.ldVal >= 0 ? I(rd(c.ldVal)) : "0")")
                    b.append("    if forced[\(key)] != x { forced[\(key)] = x; ch = true }")
                    b.append("}")
                }
                if c.clk >= 0 && fl == 0 {
                    b.append("if !loaded[\(key)] && cprev[\(key)] == 1 && (\(rd(c.clk))) == 0 {")
                    b.append("    st[\(key)] = s.seqNext(ic[\(x)], dprev + \(off), st[\(key)] != ArchStruct.NONE ? st[\(key)] : 0)")
                    b.append("    loaded[\(key)] = true; ch = true")
                    b.append("}")
                }
                if !b.isEmpty { chk.append("do { // \(iname)[\(i)]"); chk += b.map { "    " + $0 }; chk.append("}") }
                if c.clk >= 0 {
                    rem.append("do { // \(iname)[\(i)]")
                    rem.append("    cprev[\(key)] = \(I(rd(c.clk)))")
                    for j in 0..<c.nIn { rem.append("    dprev[\(off + j)] = \(I(rd(j)))") }
                    rem.append("    dhas[\(key)] = true")
                    rem.append("}")
                }
            }
        }
        var src = "    @inline(never) static func chk\(id)(_ s: ArchStruct, _ v: UnsafeMutablePointer<UInt64>) -> Bool {\n"
        src += "        let forced = s.forced!, st = s.st!, cprev = s.cprev!, dprev = s.dprev!, loaded = s.loaded!, ic = s.ic!\n"
        src += "        _ = (forced, st, cprev, dprev, loaded, ic)\n        var ch = false\n"
        for l in chk { src += "        " + l + "\n" }
        src += "        return ch\n    }\n"
        src += "    @inline(never) static func rem\(id)(_ s: ArchStruct, _ v: UnsafeMutablePointer<UInt64>) {\n"
        src += "        let cprev = s.cprev!, dprev = s.dprev!, dhas = s.dhas!\n        _ = (cprev, dprev, dhas)\n"
        for l in rem { src += "        " + l + "\n" }
        src += "    }\n"
        return src
    }

    /// Swift source of this cell's evaluate, split into functions of about `chunk` instance indices
    func genCell(_ id: Int, chunk: Int = 120) -> (decl: String, entry: String) {
        var blocks: [[String]] = []
        for x in seqs { for i in 0..<ic[x].n { var b: [String] = []; genInst(x, i, phase: 0, &b); blocks.append(b) } }
        for x in moore { for i in 0..<ic[x].n { var b: [String] = []; genInst(x, i, phase: 1, &b); blocks.append(b) } }
        for x in comb { for i in 0..<ic[x].n { var b: [String] = []; genInst(x, i, phase: 2, &b); blocks.append(b) } }
        var src = "", parts: [String] = []
        for (q, start) in stride(from: 0, to: max(blocks.count, 1), by: chunk).enumerated() {
            let fn = "gen\(id)_\(q)"
            parts.append(fn)
            src += "    @inline(never) static func \(fn)(_ s: ArchStruct, _ v: UnsafeMutablePointer<UInt64>, _ state: SState?) {\n"
            for b in blocks[start..<min(start + chunk, blocks.count)] { for l in b { src += "        " + l + "\n" } }
            src += "    }\n"
        }
        src += "    /// \(name): \(blocks.count) instance indices\n"
        src += "    static func gen\(id)(_ s: ArchStruct, _ v: UnsafeMutablePointer<UInt64>, _ state: SState?) {\n"
        for p in parts { src += "        \(p)(s, v, state)\n" }
        src += "    }\n"
        return (src, "gen\(id)")
    }

    /// the generated code for the LDI_RSNTR4 bench of checkLdi (added to the generated set, Resources/archsim_gen.txt)
    public static func writeLdiGenerated(to url: URL) throws -> (cells: Int, lines: Int) {
        try generateSet(adding: [LdiRsntr4.simlib.appendingPathComponent("dsp/cmplx/ldi_rsntr4.yml").path])
    }
    static let pkgRoot = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
    public static let genListURL = pkgRoot.appendingPathComponent("Resources/archsim_gen.txt")
    public static let genFileURL = pkgRoot.appendingPathComponent("Sources/TwosCmplt/ArchStructGen.swift")
    /// the generated set: the YAML files listed in Resources/archsim_gen.txt (one absolute path a line, '#' comments),
    /// plus `adding`; writes Sources/TwosCmplt/ArchStructGen.swift for all of them and their sub-cells (rebuild after)
    public static func generateSet(adding: [String]) throws -> (cells: Int, lines: Int) {
        useGen = false
        let old = (try? String(contentsOf: genListURL, encoding: .utf8)) ?? ""
        var paths = old.split(separator: "\n").map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty && !$0.hasPrefix("#") }
        for a in adding {
            let f = URL(fileURLWithPath: a).standardizedFileURL.resolvingSymlinksInPath().path
            if !paths.contains(f) { paths.append(f) }
        }
        let head = "# YAML files whose cells have generated code (ArchStructGen.swift); ArchSim gen YML adds one, then rebuild\n"
        try (head + paths.map { $0 + "\n" }.joined()).write(to: genListURL, atomically: true, encoding: .utf8)
        let roots = paths.compactMap { p -> ArchStruct? in
            guard FileManager.default.fileExists(atPath: p) else {
                FileHandle.standardError.write(Data("ArchSim gen: \(p) no longer exists; skipped\n".utf8)); return nil
            }
            return get(URL(fileURLWithPath: p))
        }
        return try writeGenerated(roots, to: genFileURL)
    }
    /// writes the generated file for these structs and every sub-cell struct they use; one cell per name (a second
    /// netlist with the same cell name and other contents is skipped with a warning: it is interpreted)
    public static func writeGenerated(_ roots: [ArchStruct], to url: URL) throws -> (cells: Int, lines: Int) {
        var structs: [ArchStruct] = [], fps: [String: UInt64] = [:]
        for r in roots {
            for s in r.allStructs() {
                let fp = s.fingerprint()
                if let f = fps[s.name] {
                    if f != fp { FileHandle.standardError.write(Data("ArchSim gen: two different netlists named \(s.name); only the first is generated\n".utf8)) }
                    continue
                }
                fps[s.name] = fp; structs.append(s)
            }
        }
        var decls = "", table = "", ev = "", ck = "", rm = ""
        for (id, s) in structs.enumerated() {
            let (d, e) = s.genCell(id)
            decls += d + s.genSettle(id) + "\n"
            table += "        \"\(s.name)\": (\(Self.hx(s.fingerprint())), \(id)),\n"
            ev += "        case \(id): \(e)(s, v, state)\n"
            ck += "        case \(id): return chk\(id)(s, v)\n"
            rm += "        case \(id): rem\(id)(s, v)\n"
        }
        // direct calls through a switch on the cell number (no closures: less reference counting)
        decls += """
            static func genEval(_ id: Int, _ s: ArchStruct, _ v: UnsafeMutablePointer<UInt64>, _ state: SState?) {
                switch id {
        \(ev)        default: preconditionFailure("no generated cell \\(id)")
                }
            }
            static func genChk(_ id: Int, _ s: ArchStruct, _ v: UnsafeMutablePointer<UInt64>) -> Bool {
                switch id {
        \(ck)        default: preconditionFailure("no generated cell \\(id)")
                }
            }
            static func genRem(_ id: Int, _ s: ArchStruct, _ v: UnsafeMutablePointer<UInt64>) {
                switch id {
        \(rm)        default: preconditionFailure("no generated cell \\(id)")
                }
            }

        """
        let src = """
        // GENERATED by ArchStruct.writeGenerated (Sources/TwosCmplt/ArchStructCodegen.swift); do not edit.
        // Regenerate: swift run -c release LdiRsntr4 --struct-gen, then rebuild.
        extension ArchStruct {
            nonisolated(unsafe) static let generated: [String: (fp: UInt64, id: Int)] = [
        \(table.isEmpty ? "        :\n" : table)    ]

        \(decls)}

        """
        try src.write(to: url, atomically: true, encoding: .utf8)
        return (structs.count, src.split(separator: "\n").count)
    }
}
