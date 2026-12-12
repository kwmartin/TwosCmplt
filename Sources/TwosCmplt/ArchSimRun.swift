// ArchSim requests: CarrySave's Struct (lib/arch_netlist.py) run_cycles / step simulated by the Swift port
// (ArchStruct.swift), for CarrySave lib/swift_struct.py (plan ~/.claude/plans/carrysave-swift-struct-2026-12-05.md).
//
// Request (JSON): {"yml": path, "use_models": true, "mode": "cycles" | "steps",
//                  "inputs": [{"NET": "hex", ...}, ...]  (one dict per period, values as hex of any width,
//                                                         two's complement already masked to the net's width),
//                  "save": ["NET", ...] or null (null: every net, Python's run_cycles result)}
// "cycles": run_cycles(inputs) from the empty state; "steps": step(inp, {}) for each input dict, each from the empty
// state (CarrySave scripts that call step in a loop with {}).
// Output (text): line 1 the net names, then one line per period: the hex value of each net (Python f"{x:x}").
import Foundation

extension ArchStruct {
    /// the model names the port simulates (Python MODELS / SEQ keys it covers)
    public static var modelNames: [String] { K.allCases.map(\.rawValue) }

    /// deposit a hex value of any width into input net nm of the inputs buffer
    func setInput(_ nm: String, hex: String) throws {
        guard let off = netOff[nm], let wd = width[nm], inputs.contains(nm) else {
            throw NSError(domain: "ArchSim", code: 2, userInfo: [NSLocalizedDescriptionKey: "\(name): \(nm) is not an input"])
        }
        var h = Substring(hex.hasPrefix("-") ? "" : hex), pos = 0
        precondition(!hex.hasPrefix("-"), "\(name): input \(nm) given as a negative hex value")
        while !h.isEmpty && pos < wd {
            let chunk = h.suffix(16); h = h.dropLast(chunk.count)
            guard let x = UInt64(chunk, radix: 16) else {
                throw NSError(domain: "ArchSim", code: 2, userInfo: [NSLocalizedDescriptionKey: "\(name): bad hex \(hex) for \(nm)"])
            }
            Self.deposit(inb, off + pos, min(64, wd - pos), x)
            pos += 64
        }
    }

    /// runs one request; writes the result text to out
    public static func runRequest(_ req: [String: Any], out: FileHandle) throws {
        // ARCH_NOCACHE set: the sub-cell result cache off (callSub), to measure what it gains (as checkLdi)
        if ProcessInfo.processInfo.environment["ARCH_NOCACHE"] != nil { ArchStruct.useCache = false }
        guard let yml = req["yml"] as? String else { throw NSError(domain: "ArchSim", code: 2, userInfo: [NSLocalizedDescriptionKey: "request without yml"]) }
        let s = get(URL(fileURLWithPath: yml), useModels: req["use_models"] as? Bool ?? true)
        let seq = req["inputs"] as? [[String: String]] ?? []
        let steps = (req["mode"] as? String ?? "cycles") == "steps"
        let nets = (req["save"] as? [String]) ?? s.width.keys.sorted()
        for n in nets where s.width[n] == nil {
            throw NSError(domain: "ArchSim", code: 2, userInfo: [NSLocalizedDescriptionKey: "\(s.name) has no net \(n)"])
        }
        var buf = nets.joined(separator: " ") + "\n"
        func flush() { out.write(Data(buf.utf8)); buf = "" }
        var state: SState? = nil
        for inp in seq {
            s.inb.update(repeating: 0, count: s.nwords)
            for (k, x) in inp { try s.setInput(k, hex: x) }
            let nxt = s.stepCore(steps ? nil : state)
            let r = UnsafePointer(s.v!)
            buf += nets.map { s.hex(r, $0) }.joined(separator: " ") + "\n"
            if buf.utf8.count > 1 << 20 { flush() }
            if steps { s.recycle(nxt) } else { if let o = state { s.recycle(o) }; state = nxt }
        }
        flush()
        if ProcessInfo.processInfo.environment["ARCHSIM_STATS"] != nil {   // the work counters (as checkLdi's line)
            FileHandle.standardError.write(Data(String(format: "evaluations per period %.1f (all levels), sub-cell steps %d of which %d from the result cache (%.1f %%)\n",
                Double(nEval) / Double(max(1, seq.count)), nSubCalls, nSubHits, 100 * Double(nSubHits) / Double(max(1, nSubCalls))).utf8))
        }
    }
}
