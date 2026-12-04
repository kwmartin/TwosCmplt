// Tri-state assigns (plan ~/.claude/plans/wide-nodes-swift-sim-2026-12-04.md, found in step 4).
// Multiplexer cell models (VP/ver_lib DG_MX_4X1.v, DG_MX_2X1.v, DG_MX_8X1.v, KM_MX_1_8X1.v, ...; VP =
// /home/martin/.xschem/verilogParse) drive one net from several continuous assigns,
//     assign OUT = (S[0] == 1) ? D[0] : 1'BZ,  OUT = (S[1] == 1) ? D[1] : 1'BZ, ...
// relying on high impedance: the selected assign drives, the others float. The simulator has no Z (1'BZ
// parses as 0), so the last assign would win. This pass, run as a circuit YAML is read (getCircYmlStr),
// merges such a group into one assign of nested conditionals,
//     OUT = c0 ? x0 : (c1 ? x1 : (... : (c_last ? x_last : 0)))
// (the first assign's delay kept), exact while at most one select is active (one-hot), 0 when none is
// (where the real net would float). Circuits without a Z literal are unchanged.
import Yams

public enum TriState {
    static func isZ(_ n: Node?) -> Bool {
        guard let n, n["kind"]?.string == "int", let v = n["value"]?.string else { return false }
        guard let q = v.firstIndex(of: "'") else { return false }
        return v[v.index(after: q)...].lowercased().contains("z")
    }

    /// (lvalue name, condition, value) of `assign NAME = c ? x : Z`, else nil
    static func triAssign(_ b: Node) -> (String, Node, Node)? {
        guard b["kind"]?.string == "assign", let lv = b["lvalue"], lv["kind"]?.string == "ident",
              let nm = lv["name"]?.string, let r = b["rvalue"], r["kind"]?.string == "cndexpr",
              let a = r["args"]?.sequence, a.count == 3 else { return nil }
        let args = Array(a)
        return isZ(args[2]) ? (nm, args[0], args[1]) : nil
    }

    public static func merge(_ yml: String, module: String) -> String {
        guard yml.range(of: "'[bB][zZ]", options: .regularExpression) != nil,
              let root = (try? Yams.compose(yaml: yml)) ?? nil, let top = root.mapping,
              let blocks = root["behav_blcks"]?.sequence else { return yml }
        var groups: [String: [(Node, Node)]] = [:]
        for b in blocks { if let (nm, c, x) = triAssign(b) { groups[nm, default: []].append((c, x)) } }
        if groups.isEmpty { return yml }
        func s(_ t: String) -> Node { Node(t) }
        var done: Set<String> = []
        var newBlocks: [Node] = []
        for b in blocks {
            guard let (nm, _, _) = triAssign(b), let m = b.mapping else { newBlocks.append(b); continue }
            if done.contains(nm) { continue }             // merged into the group's first assign
            done.insert(nm)
            var expr = Node([(s("kind"), s("int")), (s("value"), Node("0", Tag(.int)))])
            for (c, x) in groups[nm]!.reversed() {
                expr = Node([(s("kind"), s("cndexpr")), (s("args"), Node([c, x, expr]))])
            }
            newBlocks.append(Node(m.map { kv in kv.key.string == "rvalue" ? (kv.key, expr) : (kv.key, kv.value) },
                                  m.tag, m.style))
        }
        let pairs = top.map { kv -> (Node, Node) in
            kv.key.string == "behav_blcks" ? (kv.key, Node(newBlocks, blocks.tag, blocks.style)) : (kv.key, kv.value)
        }
        do {
            return try Yams.serialize(node: Node(pairs, top.tag, top.style))
        } catch {
            fatalError("TriState (\(module)): cannot write the rewritten YAML: \(error)")
        }
    }
}
