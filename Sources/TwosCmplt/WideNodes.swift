// Wide nodes: buses over 62 bits (plan ~/.claude/plans/wide-nodes-swift-sim-2026-12-04.md, option c2).
// TwoCmplt holds at most 62 bits (its mask (1 << nbits) - 1 lives in an Int). A circuit YAML that declares a
// wider bus (the 384-bit coefficient table [15:0][23:0] = [383:0] of KM_COEFF_GEN6 / KM_CS_MULT4 /
// KM_COEFF_MUX4) is rewritten, as it is read (getCircYmlStr), so that the bus becomes k ordinary chunk nodes
// N__w0 (bits W-1..0 of N, counted from its lsb) ... N__w<k-1>, W = the largest divisor of the width that is at
// most 62 (384: W = 48, k = 8). References are redirected:
//   - a port connection of the whole bus (ident N, or slice N[msb:lsb] of all of it): k connections, chunk to
//     chunk (a named port P becomes P__w0 ... P__w<k-1>, as the child's own wide port is split the same way);
//   - bit N[b]: N__wq[r], q = (b - lsb) / W, r = (b - lsb) % W;
//   - slice N[m:l] inside one chunk: N__wq[m - qW - lsb : l - qW - lsb];
//   - `assign N = {bits and constant slices}` to the whole bus: k assigns, one per chunk (splitAssign, 2026-12-06:
//     the converter's __concat_<inst>_<k> nets carrying KM_COEFF_GEN6's table in LDI_RSNTR1/3);
//   - anything else (the whole bus in an expression, a slice across chunks, a variable index): fatalError
//     naming the module and node, since no arithmetic is done on such buses.
// Circuits without a bus over 62 bits are returned unchanged (same text), so they run exactly as before.
import Yams

public enum WideNodes {
    public static let maxBits = 62
    /// Chunk-name infix: N -> N__w0, N__w1, ...
    public static let infix = "__w"

    struct Info { let nbits: Int; let lsb: Int; let W: Int; let k: Int }

    /// The largest divisor of n not over maxBits
    static func chunkWidth(_ n: Int) -> Int {
        for w in stride(from: maxBits, through: 1, by: -1) where n % w == 0 { return w }
        return 1
    }

    static func intOf(_ n: Node?) -> Int? {
        guard let n else { return nil }
        if let i = n.int { return i }
        return n["value"]?.int
    }

    /// (msb, lsb) of an io_port width ([a, b] or [{kind: int, value: a}, ...]) or a decl width
    /// ({kind: width, width: [...]})
    static func widthOf(_ w: Node?) -> (Int, Int)? {
        guard var w else { return nil }
        if w["kind"]?.string == "width", let inner = w["width"] { w = inner }
        guard let s = w.sequence, s.count == 2 else { return nil }
        let a = Array(s)
        guard let m = intOf(a[0]), let l = intOf(a[1]) else { return nil }
        return (m, l)
    }

    static func int(_ i: Int) -> Node { Node(String(i), Tag(.int)) }
    static func str(_ s: String) -> Node { Node(s) }

    /// A copy of mapping `n` with the values of `repl`'s keys replaced (key order kept)
    static func replacing(_ n: Node, _ repl: [String: Node]) -> Node {
        guard let m = n.mapping else { return n }
        let pairs = m.map { kv -> (Node, Node) in
            if let k = kv.key.string, let v = repl[k] { return (kv.key, v) }
            return (kv.key, kv.value)
        }
        return Node(pairs, m.tag, m.style)
    }

    /// Prefilter: could the text declare a bus of more than 62 bits (an msb of 62 or more)?
    static func mayBeWide(_ yml: String) -> Bool {
        yml.range(of: #"(value: |- )(6[2-9]|[7-9][0-9]|[0-9]{3,})\b"#, options: .regularExpression) != nil
    }

    /// The circuit YAML with every bus over 62 bits split into chunks (see the file comment).
    public static func split(_ yml: String, module: String) -> String {
        guard mayBeWide(yml), let root = (try? Yams.compose(yaml: yml)) ?? nil else { return yml }
        var wide: [String: Info] = [:]
        func register(_ name: String, _ w: Node?) {
            guard let (m, l) = widthOf(w), m - l + 1 > maxBits else { return }
            let n = m - l + 1, W = chunkWidth(n)
            wide[name] = Info(nbits: n, lsb: l, W: W, k: n / W)
        }
        for p in root["io_ports"]?.sequence ?? [] { if let nm = p["name"]?.string { register(nm, p["width"]) } }
        for g in root["decls"]?.sequence ?? [] {
            for d in g.sequence ?? [] where (d["length"]?.sequence ?? []).isEmpty {
                if let nm = d["name"]?.string { register(nm, d["width"]) }
            }
        }
        if wide.isEmpty { return yml }

        func fail(_ what: String) -> Never {
            fatalError("WideNodes (\(module)): \(what) (buses over \(maxBits) bits allow only port connections, bits and slices within one chunk)")
        }
        func chunkWidthNode(like w: Node, _ W: Int) -> Node {
            let seq = Node([Node([(str("kind"), str("int")), (str("value"), int(W - 1))]),
                            Node([(str("kind"), str("int")), (str("value"), int(0))])])
            if w["kind"]?.string == "width" { return replacing(w, ["width": seq]) }
            return seq
        }
        /// io_port or decl entry -> its k chunk entries (or itself)
        func expandDecl(_ d: Node) -> [Node] {
            guard let nm = d["name"]?.string, let info = wide[nm], let w = d["width"],
                  (d["length"]?.sequence ?? []).isEmpty else { return [d] }
            return (0..<info.k).map { replacing(d, ["name": str(nm + infix + "\($0)"), "width": chunkWidthNode(like: w, info.W)]) }
        }
        func sgInts(_ n: Node) -> [Int]? {
            guard let s = n["sgmnts"]?.sequence else { return nil }
            let v = s.compactMap { intOf($0) }
            return v.count == s.count ? v : nil
        }
        /// Is node `n` (ident, or slice of all bits) the whole of a wide bus? Returns its name.
        func wholeWide(_ n: Node) -> String? {
            guard let nm = n["name"]?.string, let info = wide[nm] else { return nil }
            switch n["kind"]?.string {
            case "ident": return nm
            case "slice":
                if let v = sgInts(n), v.count == 2, v[0] - info.lsb == info.nbits - 1, v[1] == info.lsb { return nm }
                return nil
            default: return nil
            }
        }
        /// A reference to part of a wide bus -> the chunk reference; other nodes recursed into
        func rw(_ n: Node) -> Node {
            if let m = n.mapping {
                if let nm = n["name"]?.string, let info = wide[nm], let kind = n["kind"]?.string,
                   ["ident", "bit", "slice"].contains(kind) {
                    switch kind {
                    case "bit":
                        guard let v = sgInts(n), v.count == 1 else { fail("variable bit index of \(nm)") }
                        let i = v[0] - info.lsb, q = i / info.W
                        return replacing(n, ["name": str(nm + infix + "\(q)"), "sgmnts": Node([int(i - q * info.W)])])
                    case "slice":
                        guard let v = sgInts(n), v.count == 2 else { fail("variable slice of \(nm)") }
                        let hi = v[0] - info.lsb, lo = v[1] - info.lsb, q = hi / info.W
                        guard lo / info.W == q else {
                            if wholeWide(n) != nil { fail("the whole of \(nm) outside a port connection") }
                            fail("slice \(nm)[\(v[0]):\(v[1])] crosses a chunk boundary (W = \(info.W))")
                        }
                        return replacing(n, ["name": str(nm + infix + "\(q)"),
                                             "sgmnts": Node([int(hi - q * info.W), int(lo - q * info.W)])])
                    default:
                        fail("the whole of \(nm) outside a port connection")
                    }
                }
                var pairs: [(Node, Node)] = []
                for kv in m {
                    if kv.key.string == "ports", let s = kv.value.sequence {
                        pairs.append((kv.key, Node(s.flatMap(expandPort), s.tag, s.style)))
                    } else {
                        pairs.append((kv.key, rw(kv.value)))
                    }
                }
                return Node(pairs, m.tag, m.style)
            }
            if let s = n.sequence { return Node(s.flatMap(splitAssign), s.tag, s.style) }
            return n
        }
        /// `assign N = {...}` with N a whole wide bus and the right side a concatenation of bits and constant slices
        /// (the converter's __concat_<inst>_<k> nets, e.g. the 384-bit table KC into KM_COEFF_GEN6's port in
        /// LDI_RSNTR1, 2026-12-06) -> k assigns, N__wq = its W bits (chunk q = bits qW .. qW + W - 1 of N, counted
        /// from its lsb; the concatenation is MSB first). Any other list entry: rw.
        func splitAssign(_ a: Node) -> [Node] {
            guard a["kind"]?.string == "assign", let lv = a["lvalue"], let nm = wholeWide(lv), let info = wide[nm],
                  let rv = a["rvalue"], let parts = rv["concats"]?.sequence else { return [rw(a)] }
            var bits: [Node] = []                                   // MSB first
            for p in parts {
                switch p["kind"]?.string {
                case "bit":
                    bits.append(p)
                case "slice":
                    guard let v = sgInts(p), v.count == 2, let pn = p["name"] else { fail("assign to \(nm): a variable slice") }
                    for b in stride(from: v[0], through: v[1], by: v[0] >= v[1] ? -1 : 1) {
                        bits.append(Node([(str("kind"), str("bit")), (str("name"), pn), (str("sgmnts"), Node([int(b)]))]))
                    }
                default:
                    fail("assign to \(nm): a \(p["kind"]?.string ?? "?") in its concatenation (bits and slices only)")
                }
            }
            guard bits.count == info.nbits else { fail("assign to \(nm): \(bits.count) bits for its \(info.nbits)") }
            return (0..<info.k).map { q in
                let first = info.nbits - (q + 1) * info.W           // chunk q's MSB in the MSB-first list
                let chunk = bits[first..<(first + info.W)].map(rw)
                return replacing(a, ["lvalue": Node([(str("kind"), str("ident")), (str("name"), str(nm + infix + "\(q)"))]),
                                     "rvalue": replacing(rv, ["concats": Node(Array(chunk))])])
            }
        }
        /// One instance port connection -> k chunk connections if it carries a whole wide bus
        func expandPort(_ p: Node) -> [Node] {
            guard let node = p["node"], let nm = wholeWide(node), let info = wide[nm] else { return [rw(p)] }
            let port = p["port"]?.string ?? "None"
            return (0..<info.k).map { i in
                let pn = (port == "None" || port.isEmpty) ? port : port + infix + "\(i)"
                return replacing(p, ["port": str(pn),
                                     "node": Node([(str("kind"), str("ident")), (str("name"), str(nm + infix + "\(i)"))])])
            }
        }

        guard let top = root.mapping else { return yml }
        var pairs: [(Node, Node)] = []
        for kv in top {
            switch kv.key.string {
            case "io_ports":
                let s = kv.value.sequence ?? []
                pairs.append((kv.key, Node(s.flatMap(expandDecl), s.tag, s.style)))
            case "decls":
                let s = kv.value.sequence ?? []
                pairs.append((kv.key, Node(s.map { g in
                    guard let gs = g.sequence else { return g }
                    return Node(gs.flatMap(expandDecl), gs.tag, gs.style)
                }, s.tag, s.style)))
            default:
                pairs.append((kv.key, rw(kv.value)))
            }
        }
        do {
            return try Yams.serialize(node: Node(pairs, top.tag, top.style))
        } catch {
            fatalError("WideNodes (\(module)): cannot write the rewritten YAML: \(error)")
        }
    }
}
