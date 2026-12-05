// The gate-level LDI_RSNTR4 (Resources/CircuitLib/LDI_RSNTR4.yml, simulated by simCircuit) against the model
// v2g(g = 4): the Swift counterpart of CarrySave/models/ldi_resonator/check_ldi_rsntr4.py, which runs Struct on
// SimLib dsp/cmplx/ldi_rsntr4.yml (plan ~/.claude/plans/ldi-rsntr4-swift-model-2026-12-04.md steps 4-5).
// The stimulus is built from the SimLib cell's `bench` by the rule of CarrySave tools/arch_vectors.py spec()
// (protocol clocked): the dict it writes is dumped to YAML here and decoded as Resources/SimSpcs files are.
import Foundation
import Yams

extension LdiRsntr4 {

    /// tools/arch_vectors.py PER (ps), as tools/dsp_schematic.yml testbench.per
    public static let benchPer = 2500

    /// arch_vectors.spec(tb, s, vs) for a clocked bench with vs = nRun empty vectors: the init pins high at time 0
    /// (released at 1.1*PER), the fixed inputs held throughout, preamble period n (and run period n) at (n + 1.5)*PER.
    /// Returns the decoded spec and the preamble length P.
    public static func benchSpec(_ cell: [String: Any], nRun: Int, per: Int = benchPer) -> (spec: SpecStruct, P: Int) {
        let b = cell["bench"] as! [String: Any]
        let inputs = (cell["inputs"] as! [[String: Any]]).map { ($0["name"] as! String, $0["width"] as! Int) }
        let width = Dictionary(uniqueKeysWithValues: inputs)
        let data = inputs.map { $0.0 }.filter { $0 != "CLK" }
        let ini: [String] = (b["init"] as? String).map { [$0] } ?? (b["init"] as? [String] ?? [])
        let fx = b["fixed"] as? [String: Int] ?? [:]
        let pre = b["preamble"] as? [[String: Int]] ?? []
        let val: (String, Int) -> Any = { x, v in
            width[x] == 1 ? v & 1 : "0x" + String(v & ((1 << width[x]!) - 1), radix: 16)
        }
        var ts: [[String: Any]] = [
            ["tm": 0, "vls": [["CLK", 0], ["VDD", 1], ["VSS", 0]] + data.map { [$0, val($0, ini.contains($0) ? 1 : fx[$0] ?? 0)] }],
            ["tm": "1.1*PER", "vls": ini.map { [$0, 0] }]]
        let P = pre.count
        var preKeys: [String] = []
        for p in pre { for k in p.keys.sorted() where !preKeys.contains(k) { preKeys.append(k) } }
        let benchData = b["data"] as? [String] ?? []
        let vecs = pre + [[String: Int]](repeating: [:], count: nRun)
        for (n, v) in vecs.enumerated() {
            var keys = benchData
            for k in preKeys where !keys.contains(k) { keys.append(k) }
            for k in v.keys.sorted() where !keys.contains(k) { keys.append(k) }
            let keep: (String) -> Bool = n <= P ? { data.contains($0) } : { data.contains($0) && !ini.contains($0) }
            ts.append(["tm": "\(Double(n) + 1.5)*PER", "vls": keys.filter(keep).map { [$0, val($0, v[$0] ?? 0)] }])
        }
        let sp: [String: Any] = ["module": b["name"] as! String, "Constants": ["PER": per],
                                 "Clock": [["clkNm": "CLK", "per": "PER"]], "FinishTime": "\(P + nRun + 3)*PER",
                                 "ResetRelease": "1.1*PER", "TimeSpcs": ts, "generated": true]
        do {
            let text = try Yams.dump(object: sp)
            return (try YAMLDecoder().decode(SpecStruct.self, from: text), P)
        } catch {
            preconditionFailure("bench spec: \(error)")
        }
    }

    /// The input changes of a spec, as loadSpecs makes them (clock edges merged in)
    public static func tmSpcs(_ spec: SpecStruct) -> [TimeSpec] {
        mergeTimeSpcs(spec.timeSpcs, genClkChngs(spec))
    }

    /// Step 4's validation: the rule above applied to SimLib dsp/cmplx/ldi_rsntr3.yml must give the existing
    /// Resources/SimSpcs/TST_LDI_RSNTR3.yml (same finish time, and the same (time, signal, value) changes).
    /// Returns the number of differences.
    public static func checkBenchRule() -> Int {
        let cell = loadYaml(simlib.appendingPathComponent("dsp/cmplx/ldi_rsntr3.yml"))
        let run = (cell["bench"] as! [String: Any])["run"] as! Int
        let mine = benchSpec(cell, nRun: run).spec
        let file = try! loadSpec(url: Glbls.simSpcsDir.file("TST_LDI_RSNTR3", ext: "yml"))
        let flat = { (s: SpecStruct) -> [String] in
            tmSpcs(s).flatMap { t in t.vls.map { "\(t.tm) \($0.name) \($0.value)" } }.sorted()
        }
        let a = flat(mine), f = flat(file)
        let bad = Set(a).symmetricDifference(Set(f)).count + (a.count == f.count ? 0 : 1)
            + (mine.finishTm == file.finishTm ? 0 : 1)
        print("bench rule, SimLib dsp/cmplx/ldi_rsntr3.yml vs Resources/SimSpcs/TST_LDI_RSNTR3.yml: \(a.count) and \(f.count) changes, finish \(mine.finishTm) and \(file.finishTm): \(bad) differences")
        return bad
    }

    /// check_ldi_rsntr4.py N: the gate-level cell LDI_RSNTR4, driven by its bench's stimulus, for N run periods against v2g(KCOEF, CCOEF, N,
    /// sx(O0_ST, 24), sx(O1_ST, 24), 4); XR, XQ sampled once per period after its rising clock edge; differences
    /// counted from period 1, as Python. Returns the number of differing periods.
    public static func checkCircuit(_ n: Int) -> Int {
        let t0 = Date()
        let cell = loadYaml(simlib.appendingPathComponent("dsp/cmplx/ldi_rsntr4.yml"))
        let b = cell["bench"] as! [String: Any]
        let fx = b["fixed"] as! [String: Int]
        // LDI_PER=ps: another clock period than benchPer (2500 ps), e.g. to check whether the logic settles
        let per = Int(ProcessInfo.processInfo.environment["LDI_PER"] ?? "") ?? benchPer
        let (spec, P) = benchSpec(cell, nRun: n, per: per)
        // The cell itself, as Python's Struct runs it (not the bench TST_LDI_RSNTR4: its recorders OUT_BUS24 use
        // Verilog `disable`, which CircDef cannot decode yet; they only write files, which the VM ignores anyway).
        let name = "LDI_RSNTR4"
        guard let circ = genCirc(name) else { preconditionFailure("cannot build \(name)") }
        circ.name = name
        Glbls.topCircuit = circ
        let xr = circ.nodeLU["XR"]!, xq = circ.nodeLU["XQ"]!
        var res: [(Int, Int)] = []
        // LDI_TRACE=A,B,...: print these top-level nodes (hex) once per period, for debugging
        let trace = (ProcessInfo.processInfo.environment["LDI_TRACE"] ?? "").split(separator: ",").map(String.init)
        _ = simCircuit(circ, per: per, finishTm: spec.finishTm, tmSpcs: tmSpcs(spec), onPeriod: { p in
            if !trace.isEmpty {
                print("period \(p): " + trace.map { nm in
                    circ.nodeLU[nm].map { "\(nm)=\(String(circ.nodes[$0].node.value, radix: 16))@\(circ.nodes[$0].updTm - p * per)" } ?? "\(nm)=?" }.joined(separator: " "))
            }
            Glbls.nodeChngs.removeAll(keepingCapacity: true)   // not needed here: keep memory flat
            Glbls.allChngs.removeAll(keepingCapacity: true)
        }, onHalf: { _ in
            // sample before the falling edge that ends the period, as Struct does (onPeriod comes after that edge,
            // when the registers already hold the next period's values: one period ahead of v2g)
            res.append((sx(circ.nodes[xr].node.value, 24), sx(circ.nodes[xq].node.value, 24)))
            return true
        })
        // Struct's run_cycles: period 0 (init), P preamble periods, then the run: got = res[P + 1 ...]
        let got = Array(res[(P + 1)..<min(res.count, P + 1 + n)])
        let r = v2g(fx["KCOEF"]!, fx["CCOEF"]!, got.count, sx(fx["O0_ST"]!, 24), sx(fx["O1_ST"]!, 24), 4)
        let bad = got.indices.filter { $0 >= 1 && got[$0] != (r.XR[$0], r.XQ[$0]) }
        print("periods \(got.count) differences \(bad.count) first \(Array(bad.prefix(5))) wraps \(r.wraps) seconds \(String(format: "%.1f", Date().timeIntervalSince(t0)))")
        print("first 4 got \(got.prefix(4).map { "(\($0.0), \($0.1))" }.joined(separator: ", "))")
        print("first 4 ref \((0..<min(4, got.count)).map { "(\(r.XR[$0]), \(r.XQ[$0]))" }.joined(separator: ", "))")
        return bad.count
    }
    /// The chunk values (WideNodes) of a 16-entry, 24-bit table as one 384-bit bus: entry j at bits 24j+23..24j
    public static func tableChunks(_ e: [Int]) -> [Int] {
        let W = WideNodes.chunkWidth(384)
        return (0..<(384 / W)).map { q in
            var v = 0
            for b in 0..<W { let f = q * W + b; v |= ((e[f / 24] & M24) >> (f % 24) & 1) << b }
            return v
        }
    }

    /// Plan ~/.claude/plans/wide-nodes-swift-sim-2026-12-04.md step 4: the gate-level KM_CS_MULT4 alone, with
    /// D = table(K) and n random SIG (seeded), against the model: sx(S + C, 28) == mult24(table(K), SIG, 4).
    /// SIG i applied at (i hold + 1/2) periods of 2500 ps, S and C sampled at the end of period (i + 1) hold - 1
    /// (half a period before the next SIG). Returns the differences.
    public static func checkMult(K: Int, n: Int, seed: UInt64 = 1, hold: Int = 1) -> Int {
        let name = "KM_CS_MULT4"
        guard let circ = genCirc(name) else { preconditionFailure("cannot build \(name)") }
        circ.name = name
        Glbls.topCircuit = circ
        let e = table(K)
        var rng = SplitMix64(seed: seed)
        let sigs = (0..<n).map { i in i == 0 ? 1 << 22 : Int(rng.next() & UInt64(M24)) }
        let dv = tableChunks(e).enumerated().map { SignalValue(name: "D" + WideNodes.infix + "\($0.offset)", value: $0.element) }
        var specs = [TimeSpec(tm: 0, vls: [SignalValue(name: "VDD", value: 1), SignalValue(name: "VSS", value: 0),
                                           SignalValue(name: "SIG", value: sigs[0])] + dv)]
        for i in 1..<n { specs.append(TimeSpec(tm: i * hold * benchPer + benchPer / 2, vls: [SignalValue(name: "SIG", value: sigs[i])])) }
        let s = circ.nodeLU["S"]!, c = circ.nodeLU["C"]!
        var got: [Int] = []
        _ = simCircuit(circ, per: benchPer, finishTm: n * hold * benchPer, tmSpcs: specs, onPeriod: { p in
            if (p + 1) % hold == 0 { got.append(sx(circ.nodes[s].node.value + circ.nodes[c].node.value, 28)) }
            Glbls.nodeChngs.removeAll(keepingCapacity: true)
            Glbls.allChngs.removeAll(keepingCapacity: true)
        })
        if let mux = findChild(circ, "COEFFMUX") {       // the multiplexer's view, after the last SIG
            let sig = sigs[n - 1] & M24
            print("last SIG \(String(sig, radix: 16)), COEFFMUX nodes: " + mux.nodes.filter { !$0.name.hasPrefix("__") || $0.name.hasSuffix("_1") }
                .map { "\($0.name)=\(String($0.node.value, radix: 16))" }.joined(separator: " "))
            print("expected V_i = D[nibble i] >> (16 - 4i), i = 0..4: " + (0..<5).map {
                String((e[(sig >> (4 * $0)) & 15] & M24) >> (16 - 4 * $0), radix: 16) }.joined(separator: " ")
                + ", V5 = D[SIG[22:20]]: " + String(e[(sig >> 20) & 7] & M24, radix: 16))
        }
        if let mx = findChild(circ, ProcessInfo.processInfo.environment["LDI_CHILD"] ?? "MX0_0") {
            print("child kind \(mx.kind) nodes: " + mx.nodes.map { "\($0.name)=\(String($0.node.value, radix: 16))" }.joined(separator: " "))
            print("child oPrts: " + mx.oPrts.map { "\($0.port)->\($0.node) bit \($0.extlBitIndex.map(String.init) ?? "-")" }.joined(separator: ", "))
        }
        var bad = 0
        for i in 0..<min(n, got.count) {
            let ref = mult24(e, sigs[i], 4)
            if got[i] != ref {
                bad += 1
                if bad <= 8 { print("SIG \(String(sigs[i], radix: 16)): S+C \(got[i]) model \(ref) diff \(got[i] - ref) (\(String(got[i] - ref, radix: 16)))") }
            }
        }
        print("\(name) K \(K): \(got.count) of \(n) SIG, differences \(bad)")
        return bad
    }

    /// Step 3 of the plan: v2g against the dump of Python's v2g (a scratch run of the plan's dump script: per case and
    /// sweep point a file of XR XQ for all n + skip periods, and meta.yaml with K4, C, wraps and measure()). Compares
    /// K4, C, every sample and the wraps, and prints Swift's measure() beside Python's. Returns the differences.
    public static func compareDump(_ dir: URL) -> Int {
        let meta = loadYaml(dir.appendingPathComponent("meta.yaml"))
        var total = 0
        func samples(_ file: String) -> [(Int, Int)] {
            let text = try! String(contentsOf: dir.appendingPathComponent(file), encoding: .utf8)
            return text.split(separator: "\n").map { l in
                let f = l.split(separator: " "); return (Int(f[0])!, Int(f[1])!)
            }
        }
        func diff(_ id: String, _ py: [(Int, Int)], _ r: (XR: [Int], XQ: [Int], wraps: Int), _ wraps: Int) -> Int {
            var bad = py.count == r.XR.count ? 0 : 1
            for i in 0..<min(py.count, r.XR.count) where py[i] != (r.XR[i], r.XQ[i]) { bad += 1 }
            if wraps != r.wraps { bad += 1 }
            print("\(pad(id, 14))  \(py.count) periods  wraps \(r.wraps) (Python \(wraps))  differences \(bad)")
            return bad
        }
        let cs = meta["cases"] as! [String: Any]
        for name in cases {
            let m = cs[name] as! [String: Any]
            let K4 = k4(name), C = cOf(K4)
            total += (K4 == m["K4"] as! Int ? 0 : 1) + (C == m["C"] as! Int ? 0 : 1)
            let r = v2g(K4, C, nAll, int(start, "v1") * 16, int(start, "w") * 16, 4)
            total += diff(name, samples("\(name)_X.txt"), r, m["wraps"] as! Int)
            let k = Double(K4) / pow(2, 20)
            let mine = measure(trunc20(r.XR), trunc20(r.XQ), asin(k / 2) / Double.pi)
            let py = m["measure"] as! [String: Any]
            print("    Fm Swift \(mine["fm"]!)")
            for key in ["tone", "spur", "sfdr", "tot", "near"] {
                let a = Double(mine[key]!)!, b = Double("\(py[key]!)")!
                let tol = key == "sfdr" ? 0.1 : 0.01
                if abs(a - b) > tol + 1e-9 { total += 1 }
                print("    \(key) Swift \(mine[key]!) Python \(py[key]!)\(abs(a - b) > tol + 1e-9 ? "  DIFFERENT" : "")")
            }
        }
        let sw = cfg["sweep"] as! [String: Any]
        for (i, p) in (meta["sweep"] as! [[String: Any]]).enumerated() {
            let P = num(sw["p_min"]) * pow(num(sw["p_max"]) / num(sw["p_min"]), Double(i) / Double(int(sw, "count") - 1))
            let K4 = pyRound(2 * sin(Double.pi / P) * pow(2, 20)), K24 = pyRound(2 * sin(Double.pi / P) * pow(2, 23))
            let C = cOf(K4)
            total += (K4 == p["K4"] as! Int ? 0 : 1) + (K24 == p["K24"] as! Int ? 0 : 1) + (C == p["C"] as! Int ? 0 : 1)
            let r = v2g(K4, C, nAll, int(start, "v1") * 16, int(start, "w") * 16, int(sw, "g"))
            total += diff("sweep\(i)", samples("sweep\(i)_X.txt"), r, p["wraps"] as! Int)
            let wb = refRun(K24, 24).wraps
            if wb != p["wraps_ref"] as! Int { total += 1; print("    reference wraps \(wb) (Python \(p["wraps_ref"]!))  DIFFERENT") }
        }
        print("total differences \(total)")
        return total
    }
}


/// The sub-circuit instance `name` anywhere below `circ` (depth first), for debugging
func findChild(_ circ: Circuit, _ name: String) -> Circuit? {
    for c in circ.vCircs + circ.cCircs {
        if c.name == name { return c }
        if let f = findChild(c, name) { return f }
    }
    return nil
}
