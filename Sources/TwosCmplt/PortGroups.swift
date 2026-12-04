// Output port groups (plan ~/.claude/plans/wide-nodes-swift-sim-2026-12-04.md, bug A).
// VP/parse_ast.py (VP = /home/martin/.xschem/verilogParse) turns a port connection that is a group of nets
// ({S2_28, S2[27], ..., S2[0]}) into a new wire __concat_<inst>_<port> plus `assign __concat = {group}`.
// That is right for an input pin, but for an OUTPUT pin it is the wrong way round: the child drives the wire
// and the group is never driven (LDI_RSNTR4: ADD1/ADD2 sum and carry, S1/C1/S2/C2 stuck at 0). parse_ast cannot
// see the child's pin directions; the simulator can (it loads every child), so this pass, run as a circuit
// YAML is read (getCircYmlStr), reverses such assigns: `assign {S2_28, S2[27:0]} = __concat_ADD2_3`
// (runs of consecutive bits of one bus merged into a slice). Circuits without such a wire are unchanged.
import Yams

public enum PortGroups {
    nonisolated(unsafe) static var outputsOf: [String: (names: [String], isOut: [Bool])] = [:]

    /// The io_port names of a module and whether each is an output ([] if it is not a CircuitLib module)
    static func ports(_ module: String) -> (names: [String], isOut: [Bool]) {
        if let p = outputsOf[module] { return p }
        var r: (names: [String], isOut: [Bool]) = ([], [])
        if let text = try? getCircYmlStr(named: module), let root = (try? Yams.compose(yaml: text)) ?? nil {
            for p in root["io_ports"]?.sequence ?? [] {
                r.names.append(p["name"]?.string ?? "")
                r.isOut.append(p["direct"]?.string?.hasPrefix("Output") ?? false)
            }
        }
        outputsOf[module] = r
        return r
    }

    static func str(_ s: String) -> Node { Node(s) }
    static func int(_ i: Int) -> Node { Node(String(i), Tag(.int)) }

    /// rvalue concat segments -> lvalue parts, runs of descending bits of one name merged into a slice
    static func lvalueParts(_ segs: [Node]) -> [Node] {
        var out: [Node] = []
        var run: (name: String, hi: Int, lo: Int)? = nil
        func flush() {
            guard let r = run else { return }
            if r.hi == r.lo {
                out.append(Node([(str("kind"), str("bit")), (str("name"), str(r.name)), (str("sgmnts"), Node([int(r.hi)]))]))
            } else {
                out.append(Node([(str("kind"), str("slice")), (str("name"), str(r.name)),
                                 (str("sgmnts"), Node([int(r.hi), int(r.lo)]))]))
            }
            run = nil
        }
        for s in segs {
            if s["kind"]?.string == "bit", let nm = s["name"]?.string,
               let b = s["sgmnts"]?.sequence.flatMap({ Array($0).first })?.int {
                if let r = run, r.name == nm, r.lo - 1 == b { run = (nm, r.hi, b); continue }
                flush(); run = (nm, b, b)
            } else {
                flush(); out.append(s)
            }
        }
        flush()
        return out
    }

    /// The circuit YAML with every assign of a __concat wire that is driven by an output pin reversed.
    public static func fixOutputs(_ yml: String, module: String) -> String {
        guard yml.contains("__concat_"), let root = (try? Yams.compose(yaml: yml)) ?? nil,
              let top = root.mapping, let blocks = root["behav_blcks"]?.sequence else { return yml }
        // wires connected to an output pin of an instance
        var outWires: Set<String> = []
        for b in blocks {
            guard let child = b["module"]?.string, let ps = b["ports"]?.sequence else { continue }
            let cp = ports(child)
            for (i, p) in ps.enumerated() {
                guard let nm = p["node"]?["name"]?.string, p["node"]?["kind"]?.string == "ident",
                      nm.hasPrefix("__concat_") else { continue }
                let port = p["port"]?.string ?? "None"
                let j = (port == "None" || port.isEmpty) ? i : (cp.names.firstIndex(of: port) ?? -1)
                if j >= 0, j < cp.isOut.count, cp.isOut[j] { outWires.insert(nm) }
            }
        }
        if outWires.isEmpty { return yml }
        var changed = 0
        let newBlocks: [Node] = blocks.map { b in
            guard b["kind"]?.string == "assign", let lv = b["lvalue"], lv["kind"]?.string == "ident",
                  let w = lv["name"]?.string, outWires.contains(w),
                  let segs = b["rvalue"]?["concats"]?.sequence, let m = b.mapping else { return b }
            changed += 1
            let newL = Node([(str("kind"), str("concat")), (str("parts"), Node(lvalueParts(Array(segs))))])
            let newR = Node([(str("kind"), str("ident")), (str("name"), str(w))])
            return Node(m.map { kv -> (Node, Node) in
                switch kv.key.string {
                case "lvalue": return (kv.key, newL)
                case "rvalue": return (kv.key, newR)
                default: return (kv.key, kv.value)
                }
            }, m.tag, m.style)
        }
        if changed == 0 { return yml }
        let pairs = top.map { kv -> (Node, Node) in
            kv.key.string == "behav_blcks" ? (kv.key, Node(newBlocks, blocks.tag, blocks.style)) : (kv.key, kv.value)
        }
        do {
            return try Yams.serialize(node: Node(pairs, top.tag, top.style))
        } catch {
            fatalError("PortGroups (\(module)): cannot write the rewritten YAML: \(error)")
        }
    }
}
