// BitNetlist: a circuit YAML (Resources/CircuitLib) flattened to single bits, the reference for the timed gate-level
// simulator (plan ~/.claude/plans/gate-level-ldi-rsntr4-checked-sim-2026-12-04.md, steps 1-4).
//   - flattening: instance ports are positional; the parent's port bits (MSB first, over the whole port list) are
//     matched in order to the child's pin bits, so pin groups such as {VDD,VSS} need no special case; an assign in
//     a parent cell is pure wiring (`__concat_*` = a group of bits) and joins its bits into one net (union-find),
//     whatever its direction;
//   - a leaf cell (no sub-instances) is combinational unless it has an edge-triggered `always` block. Each
//     combinational leaf becomes a truth table over its input bits (VDD, VSS included); an output with no active
//     driver or two (tri-state assigns, `1'BZ`) is undefined and stops the run (a design error, designer
//     2026-12-04). Registers run their own `initial`/`always` blocks, read from the YAML;
//   - cycle semantics are CarrySave Struct.step() (lib/arch_netlist.py): CLK falls at the start of each period and
//     rises in the middle; a register loads when its clock pin falls (CLK, its complement or a derived clock), from
//     its inputs as they were just before that CLK edge; an active-high asynchronous pin (posedge in the block's
//     sensitivity list: R, INIT) acts at once with the current values. The logic is re-evaluated until it settles.
import Foundation
import Yams

public final class BitNetlist {
    typealias Y = [String: Any]

    // MARK: - YAML helpers

    nonisolated(unsafe) static var ymlCache: [String: Y] = [:]
    static func yml(_ m: String) -> Y {
        if let d = ymlCache[m] { return d }
        let d = LdiRsntr4.loadYaml(Glbls.circLibDir.appendingPathComponent("\(m).yml"))
        ymlCache[m] = d
        return d
    }
    static func int(_ a: Any?) -> Int? {
        if let i = a as? Int { return i }
        if let d = a as? Double { return Int(d) }
        if let s = a as? String { return Int(s) }
        if let d = a as? Y { return int(d["value"]) }
        return nil
    }
    /// A width in any of the YAML's forms: [m, l], [{kind: int, value}...], {kind: width, width: [...]}
    static func range(_ w: Any?) -> (msb: Int, lsb: Int)? {
        if let d = w as? Y { return range(d["width"]) }
        guard let a = w as? [Any], a.count == 2, let m = int(a[0]), let l = int(a[1]) else { return nil }
        return (m, l)
    }
    static func decls(_ d: Y) -> [Y] {
        ((d["decls"] as? [Any]) ?? []).flatMap { ($0 as? [Any])?.compactMap { $0 as? Y } ?? [($0 as? Y)].compactMap { $0 } }
    }
    static func blocks(_ d: Y) -> [Y] { (d["behav_blcks"] as? [Any])?.compactMap { $0 as? Y } ?? [] }
    static func isLeaf(_ d: Y) -> Bool { !blocks(d).contains { $0["module"] != nil } }
    /// io_ports in order: name, output?, msb, lsb (direction and width from io_ports, else from decls)
    static func ports(_ d: Y) -> [(name: String, out: Bool, msb: Int, lsb: Int)] {
        // a name may be declared twice (DG_SE2DIFF_1X2: OUTP as Wire and as Output): the Input/Output one gives the direction
        let isDir = { (x: Y) in ["Input", "Output", "Inout"].contains(x["kind"] as? String ?? "") }
        let dl = Dictionary(decls(d).compactMap { x in (x["name"] as? String).map { ($0, x) } },
                            uniquingKeysWith: { a, b in isDir(a) ? a : b })
        return ((d["io_ports"] as? [Any]) ?? []).compactMap { $0 as? Y }.map { p in
            let n = p["name"] as! String
            let dir = (p["direct"] as? String) ?? (dl[n]?["kind"] as? String) ?? "Input"
            let r = range(p["width"]) ?? range(dl[n]?["width"]) ?? (0, 0)
            return (n, dir.hasPrefix("Output"), r.msb, r.lsb)
        }
    }
    static func num(_ a: Any?) -> Double {
        if let d = a as? Double { return d }
        if let i = a as? Int { return Double(i) }
        if let l = a as? [Any] { return l.map { num($0) }.max() ?? 0 }
        if let d = a as? Y {
            if let v = d["value"] { return num(v) }
            let args = (d["args"] as? [Any] ?? []).map { num($0) }
            switch d["oper"] as? String {
            case "Times:": return args.reduce(1, *)
            case "BPlus:": return args.reduce(0, +)
            default: return args.first ?? 0
            }
        }
        return 0
    }
    @inline(__always) static func mask(_ w: Int) -> Int { w >= 63 ? -1 : (1 << w) - 1 }

    // MARK: - Leaf cell models

    indirect enum Expr {
        case v(Int), bit(Int, Int), slice(Int, Int, Int), const(Int), z, time
        case not(Expr, Int), lnot(Expr), op(String, Expr, Expr), cnd(Expr, Expr, Expr), cat([(Expr, Int)])
    }
    indirect enum Stmt { case set(Int, Int?, Expr, Bool), ifs(Expr, [Stmt], [Stmt]) }
    struct Always { let edges: [(edge: String, v: Int)]; let body: [Stmt]; var level: Bool { !edges.contains { $0.edge != "all" } } }

    final class Leaf {
        let name: String
        var vars: [(name: String, lsb: Int, width: Int)] = []
        var idx: [String: Int] = [:]
        var pins: [(name: String, out: Bool, v: Int)] = []
        var assigns: [(v: Int, bit: Int?, e: Expr)] = []
        var gates: [(type: String, out: Int, ins: [Int])] = []
        var initial: [Stmt] = []
        var always: [Always] = []
        var delay = 0.0
        var inBits: [(v: Int, b: Int)] = []     // input pin bits, pin order, lsb first
        var outBits: [(v: Int, b: Int)] = []
        var table: [Int] = []                   // comb: outputs packed per input index; -1 = undefined
        var isReg: Bool { always.contains { !$0.level } }
        init(_ name: String) { self.name = name }

        func addVar(_ n: String, _ lsb: Int, _ w: Int) -> Int {
            if let i = idx[n] { return i }
            vars.append((n, lsb, w)); idx[n] = vars.count - 1
            return vars.count - 1
        }
        func v(_ n: String) -> Int {
            guard let i = idx[n] else { fatalError("BitNetlist: \(name): unknown name \(n)") }
            return i
        }
        func expr(_ a: Any) -> Expr {
            guard let n = a as? Y else { fatalError("BitNetlist: \(name): expression \(a)") }
            switch n["kind"] as? String {
            case "ident": return .v(v(n["name"] as! String))
            case "bit":
                let i = v(n["name"] as! String)
                return .bit(i, BitNetlist.int((n["sgmnts"] as! [Any])[0])! - vars[i].lsb)
            case "slice":
                let i = v(n["name"] as! String), s = (n["sgmnts"] as! [Any]).map { BitNetlist.int($0)! - vars[i].lsb }
                return .slice(i, min(s[0], s[1]), max(s[0], s[1]))
            case "int":
                if let s = n["value"] as? String {
                    if s.uppercased().contains("Z") { return .z }
                    let parts = s.split(separator: "'")
                    if parts.count == 2 {
                        let body = parts[1].dropFirst(), base: Int
                        switch parts[1].first?.uppercased() { case "B": base = 2; case "H": base = 16; case "O": base = 8; default: base = 10 }
                        return .const(Int(body, radix: base) ?? 0)
                    }
                    return .const(Int(s) ?? 0)
                }
                return .const(BitNetlist.int(n["value"]) ?? 0)
            case "float": return .const(Int(BitNetlist.num(n["value"])))
            case "sys_tm": return .time
            case "uexpr":
                let x = expr((n["args"] as! [Any])[0])
                return (n["oper"] as? String) == "Ulnot:" ? .lnot(x) : .not(x, width(x))
            case "gt_expr", "bexpr", "cmpr_expr":
                let args = (n["args"] as! [Any]).map { expr($0) }
                return args.dropFirst().reduce(args[0]) { .op(n["oper"] as! String, $0, $1) }
            case "cmpr_ident": return .v(v(n["node"] as! String))
            case "cmpr_unary": return expr(n["arg"]!)
            case "cndexpr":
                let a = (n["args"] as! [Any]).map { expr($0) }
                return .cnd(a[0], a[1], a[2])
            default:
                if let s = (n["sgmnts"] ?? n["concats"]) as? [Any] { return .cat(s.map { let e = expr($0); return (e, width(e)) }) }
                fatalError("BitNetlist: \(name): expression kind \(n["kind"] ?? "none")")
            }
        }
        func width(_ e: Expr) -> Int {
            switch e {
            case .v(let i): return vars[i].width
            case .bit: return 1
            case .slice(_, let lo, let hi): return hi - lo + 1
            case .const, .time: return 32
            case .z: return 1
            case .not(_, let w): return w
            case .lnot: return 1
            case .op(let o, let a, let b):
                return ["BEq:", "BNotEq:", "BLessThan:", "BGreaterThan:", "BLor:", "BLand:", "BLessEq:", "BGreaterEq:"].contains(o) ? 1 : max(width(a), width(b))
            case .cnd(_, let a, let b): return max(width(a), width(b))
            case .cat(let p): return p.reduce(0) { $0 + $1.1 }
            }
        }
        func lhs(_ a: Any) -> (Int, Int?) {
            let n = a as! Y, i = v(n["name"] as! String)
            if (n["kind"] as? String) == "bit" { return (i, BitNetlist.int((n["sgmnts"] as! [Any])[0])! - vars[i].lsb) }
            return (i, nil)
        }
        func stmts(_ a: Any?) -> [Stmt] {
            let list: [Any] = (a as? [Any]) ?? (a.map { [$0] } ?? [])
            return list.compactMap { x in
                let s = x as! Y
                switch s["kind"] as? String {
                case "blckst", "noblckst":
                    let (i, b) = lhs(s["lvalue"]!)
                    return .set(i, b, expr(s["rvalue"]!), (s["kind"] as? String) == "noblckst")
                case "ifst": return .ifs(expr(s["cmpr_expr"]!), stmts(s["iftrue"]), stmts(s["ifelse"]))
                default: fatalError("BitNetlist: \(name): statement kind \(s["kind"] ?? "none")")
                }
            }
        }

        // evaluation (nil = high impedance)
        func ev(_ e: Expr, _ env: [Int], _ t: Int) -> Int? {
            switch e {
            case .v(let i): return env[i]
            case .bit(let i, let b): return (env[i] >> b) & 1
            case .slice(let i, let lo, let hi): return (env[i] >> lo) & BitNetlist.mask(hi - lo + 1)
            case .const(let c): return c
            case .z: return nil
            case .time: return t
            case .not(let a, let w): return ev(a, env, t).map { ~$0 & BitNetlist.mask(w) }
            case .lnot(let a): return ev(a, env, t).map { $0 == 0 ? 1 : 0 }
            case .op(let o, let a, let b):
                guard let x = ev(a, env, t), let y = ev(b, env, t) else { return nil }
                switch o {
                case "BAnd:": return x & y
                case "BOr:": return x | y
                case "BXor:": return x ^ y
                case "BEq:": return x == y ? 1 : 0
                case "BNotEq:": return x != y ? 1 : 0
                case "BLessThan:": return x < y ? 1 : 0
                case "BGreaterThan:": return x > y ? 1 : 0
                case "BLessEq:": return x <= y ? 1 : 0
                case "BGreaterEq:": return x >= y ? 1 : 0
                case "BLor:": return (x != 0 || y != 0) ? 1 : 0
                case "BLand:": return (x != 0 && y != 0) ? 1 : 0
                case "BPlus:": return x &+ y
                case "BMinus:": return x &- y
                case "Times:": return x &* y
                default: fatalError("BitNetlist: \(name): operator \(o)")
                }
            case .cnd(let c, let a, let b):
                guard let x = ev(c, env, t) else { return nil }
                return x != 0 ? ev(a, env, t) : ev(b, env, t)
            case .cat(let p):
                var r = 0
                for (e, w) in p { guard let x = ev(e, env, t) else { return nil }; r = (r << w) | (x & BitNetlist.mask(w)) }
                return r
            }
        }
        func write(_ env: inout [Int], _ i: Int, _ b: Int?, _ x: Int) {
            if let b { env[i] = (env[i] & ~(1 << b)) | ((x & 1) << b) } else { env[i] = x & BitNetlist.mask(vars[i].width) }
        }
        func exec(_ ss: [Stmt], _ env: inout [Int], _ nba: inout [(Int, Int?, Int)], _ t: Int) {
            for s in ss {
                switch s {
                case .set(let i, let b, let e, let nb):
                    let x = ev(e, env, t) ?? 0
                    if nb { nba.append((i, b, x)) } else { write(&env, i, b, x) }
                case .ifs(let c, let a, let b):
                    if (ev(c, env, t) ?? 0) != 0 { exec(a, &env, &nba, t) } else { exec(b, &env, &nba, t) }
                }
            }
        }
        /// Internal logic of a register cell: assigns and level-sensitive always blocks, to a fixed point
        func settleInternal(_ env: inout [Int], _ t: Int) {
            for _ in 0..<10 {
                var changed = false
                for a in assigns {
                    guard let x = ev(a.e, env, t) else { continue }
                    let old = env[a.v]; write(&env, a.v, a.bit, x); if env[a.v] != old { changed = true }
                }
                for al in always where al.level {
                    var nba: [(Int, Int?, Int)] = []
                    let old = env
                    exec(al.body, &env, &nba, t)
                    for (i, b, x) in nba { write(&env, i, b, x) }
                    if env != old { changed = true }
                }
                if !changed { return }
            }
        }
        /// Combinational: one evaluation of all assigns/gates for given inputs; nil if an output is undefined
        func combOut(_ env0: [Int]) -> Int? {
            var env = env0
            var groups: [Int: [(Int?, Int?)]] = [:]   // (var, bit) key -> (bit, value) of each driver
            for _ in 0..<8 {
                groups.removeAll()
                for a in assigns { groups[a.v * 1024 + (a.bit ?? 1023), default: []].append((a.bit, ev(a.e, env, 1_000_000))) }
                for g in gates {
                    let x = g.ins.map { env[$0] & 1 }
                    var r: Int
                    switch g.type {
                    case "buf": r = x[0]
                    case "not", "inv": r = 1 - x[0]
                    case "and": r = x.reduce(1, &)
                    case "nand": r = 1 - x.reduce(1, &)
                    case "or": r = x.reduce(0, |)
                    case "nor": r = 1 - x.reduce(0, |)
                    case "xor": r = x.reduce(0, ^)
                    case "xnor": r = 1 - x.reduce(0, ^)
                    default: fatalError("BitNetlist: \(name): gate \(g.type)")
                    }
                    groups[g.out * 1024 + 1023, default: []].append((nil, r))
                }
                var next = env
                for (key, ds) in groups {
                    let i = key / 1024
                    let active = ds.compactMap { d in d.1.map { (d.0, $0) } }
                    if ds.count > 1 || active.count != ds.count {           // tri-state group: exactly one active driver
                        if active.count != 1 { if pins.contains(where: { $0.v == i && $0.out }) { return nil } else { continue } }
                    }
                    for (b, x) in active { write(&next, i, b, x) }
                }
                if next == env { break }
                env = next
            }
            var r = 0
            for (k, ob) in outBits.enumerated() { r |= ((env[ob.v] >> ob.b) & 1) << k }
            return r
        }
    }

    nonisolated(unsafe) static var leafCache: [String: Leaf] = [:]
    static func leaf(_ m: String) -> Leaf {
        if let l = leafCache[m] { return l }
        let d = yml(m), L = Leaf(m)
        for p in ports(d) { L.pins.append((p.name, p.out, L.addVar(p.name, min(p.msb, p.lsb), abs(p.msb - p.lsb) + 1))) }
        for x in decls(d) {
            let r = range(x["width"]) ?? ((x["kind"] as? String) == "Integer" ? (31, 0) : (0, 0))
            _ = L.addVar(x["name"] as! String, min(r.msb, r.lsb), abs(r.msb - r.lsb) + 1)
        }
        for b in blocks(d) {
            switch b["kind"] as? String {
            case "assign":
                let (i, bit) = L.lhs(b["lvalue"]!)
                L.assigns.append((i, bit, L.expr(b["rvalue"]!)))
                L.delay = max(L.delay, num(b["delay"]))
            case "gate":
                let ps = (b["ports"] as! [Any]).map { ($0 as? String) ?? (($0 as? Y)?["name"] as? String) ?? "" }
                L.gates.append((b["gate"] as! String, L.v(ps[0]), ps.dropFirst().map { L.v($0) }))
                L.delay = max(L.delay, num(b["delay"]))
            case "initial": L.initial += L.stmts(b["stmnts"])
            case "always":
                let e = ((b["onlyif"] as? [Any]) ?? []).compactMap { $0 as? Y }.compactMap { o -> (String, Int)? in
                    guard let n = o["node"] as? String, let i = L.idx[n] else { return nil }
                    return ((o["edge"] as? String) ?? "all", i)
                }
                L.always.append(Always(edges: e, body: L.stmts(b["stmnts"])))
            default: fatalError("BitNetlist: \(m): block kind \(b["kind"] ?? "none")")
            }
        }
        for p in L.pins {
            for b in 0..<L.vars[p.v].width { if p.out { L.outBits.append((p.v, b)) } else { L.inBits.append((p.v, b)) } }
        }
        if !L.isReg {
            precondition(L.inBits.count <= 16, "BitNetlist: \(m): \(L.inBits.count) input bits, too many for a table")
            L.table = (0..<(1 << L.inBits.count)).map { k in
                var env = [Int](repeating: 0, count: L.vars.count)
                for (j, ib) in L.inBits.enumerated() { env[ib.v] |= ((k >> j) & 1) << ib.b }
                return L.combOut(env) ?? -1
            }
        }
        leafCache[m] = L
        return L
    }

    // MARK: - Flattened netlist

    public struct Cell {
        public let path: String
        let leaf: Leaf
        var ins: [Int]          // nets of leaf.inBits
        var outs: [Int]         // nets of leaf.outBits
        public var module: String { leaf.name }
    }
    public let top: String
    public private(set) var cells: [Cell] = []
    var uf: [Int] = []
    var netName: [String] = []
    public private(set) var topPins: [(name: String, out: Bool, lsb: Int, nets: [Int])] = []
    var implicitNets: [String] = []
    var const0 = -1, const1 = -1

    func newNet(_ name: String) -> Int { uf.append(uf.count); netName.append(name); return uf.count - 1 }
    func find(_ x: Int) -> Int { var x = x; while uf[x] != x { uf[x] = uf[uf[x]]; x = uf[x] }; return x }
    func union(_ a: Int, _ b: Int) {
        let ra = find(a), rb = find(b)
        if ra == rb { return }
        // keep the name nearest the top (fewest dots), so reports use top-level names
        let da = netName[ra].filter { $0 == "." }.count, db = netName[rb].filter { $0 == "." }.count
        if db < da { uf[ra] = rb } else { uf[rb] = ra }
    }
    public func name(_ n: Int) -> String { netName[find(n)] }

    public init(top: String) {
        self.top = top
        const0 = newNet("1'b0"); const1 = newNet("1'b1")
        var bind: [String: [Int]] = [:]
        for p in BitNetlist.ports(BitNetlist.yml(top)) {
            let w = abs(p.msb - p.lsb) + 1, lsb = min(p.msb, p.lsb)
            let nets = (0..<w).map { newNet(w == 1 ? p.name : "\(p.name)[\(lsb + $0)]") }
            bind[p.name] = nets
            topPins.append((p.name, p.out, lsb, nets))
        }
        elaborate(top, top, bind)
        for i in cells.indices { cells[i].ins = cells[i].ins.map { find($0) }; cells[i].outs = cells[i].outs.map { find($0) } }
        for i in topPins.indices { topPins[i].nets = topPins[i].nets.map { find($0) } }
    }

    func elaborate(_ m: String, _ path: String, _ bind: [String: [Int]]) {
        let d = BitNetlist.yml(m)
        var scope: [String: (lsb: Int, nets: [Int])] = [:]
        for p in BitNetlist.ports(d) {
            let w = abs(p.msb - p.lsb) + 1, lsb = min(p.msb, p.lsb)
            scope[p.name] = (lsb, bind[p.name] ?? (0..<w).map { newNet("\(path).\(p.name)[\(lsb + $0)]") })
        }
        for x in BitNetlist.decls(d) {
            let n = x["name"] as! String
            if scope[n] != nil { continue }
            let r = BitNetlist.range(x["width"]) ?? (0, 0), w = abs(r.msb - r.lsb) + 1, lsb = min(r.msb, r.lsb)
            scope[n] = (lsb, (0..<w).map { newNet(w == 1 ? "\(path).\(n)" : "\(path).\(n)[\(lsb + $0)]") })
        }
        func expand(_ a: Any) -> [Int] {        // MSB first
            guard let n = a as? Y else { fatalError("BitNetlist: \(path): node \(a)") }
            let nm = n["name"] as? String ?? ""
            func s() -> (lsb: Int, nets: [Int]) {
                if let x = scope[nm] { return x }
                implicitNets.append("\(path).\(nm)")
                let x = (0, [newNet("\(path).\(nm)")]); scope[nm] = x
                return x
            }
            switch n["kind"] as? String {
            case "ident": return s().nets.reversed()
            case "bit": let x = s(); return [x.nets[BitNetlist.int((n["sgmnts"] as! [Any])[0])! - x.lsb]]
            case "slice":
                let x = s(), b = (n["sgmnts"] as! [Any]).map { BitNetlist.int($0)! }
                return (b[0] >= b[1] ? Array(stride(from: b[0], through: b[1], by: -1)) : Array(b[0]...b[1])).map { x.nets[$0 - x.lsb] }
            case "int":
                let v = BitNetlist.int(n["value"]) ?? 0
                return [v & 1 == 1 ? const1 : const0]
            default:
                if let sg = (n["sgmnts"] ?? n["concats"]) as? [Any] { return sg.flatMap { expand($0) } }
                fatalError("BitNetlist: \(path): node kind \(n["kind"] ?? "none")")
            }
        }
        for b in BitNetlist.blocks(d) {
            if let child = b["module"] as? String {
                let inst = "\(path).\(b["name"] as! String)"
                let bits = ((b["ports"] as? [Any]) ?? []).flatMap { expand(($0 as! Y)["node"]!) }
                let cp = BitNetlist.ports(BitNetlist.yml(child))
                let need = cp.reduce(0) { $0 + abs($1.msb - $1.lsb) + 1 }
                guard bits.count == need else {
                    fatalError("BitNetlist: \(inst) (\(child)): \(bits.count) bits connected, its pins have \(need)")
                }
                var cb: [String: [Int]] = [:], k = 0
                for p in cp {
                    let w = abs(p.msb - p.lsb) + 1
                    cb[p.name] = Array(bits[k..<(k + w)].reversed()); k += w
                }
                if BitNetlist.isLeaf(BitNetlist.yml(child)) {
                    let L = BitNetlist.leaf(child)
                    let net = { (ib: (v: Int, b: Int)) in cb[L.vars[ib.v].name]![ib.b] }
                    cells.append(Cell(path: inst, leaf: L, ins: L.inBits.map(net), outs: L.outBits.map(net)))
                } else {
                    elaborate(child, inst, cb)
                }
            } else if (b["kind"] as? String) == "assign" {
                let rv = b["rvalue"] as! Y
                if let k = rv["kind"] as? String, !["ident", "bit", "slice", "concat"].contains(k) {
                    fatalError("BitNetlist: \(path): logic (\(k)) in an assign of a parent cell")
                }
                let l = expand(b["lvalue"]!), r = expand(rv)
                guard l.count == r.count else { fatalError("BitNetlist: \(path): assign of \(r.count) bits to \(l.count)") }
                for (x, y) in zip(l, r) { union(x, y) }
            } else {
                fatalError("BitNetlist: \(path): block kind \(b["kind"] ?? "none") in a parent cell")
            }
        }
    }

    // MARK: - Drivers, readers, structural checks (plan step 3)

    public private(set) lazy var drivers: [Int: [Int]] = {     // net -> cells driving it
        var r: [Int: [Int]] = [:]
        for (i, c) in cells.enumerated() { for n in c.outs { r[n, default: []].append(i) } }
        return r
    }()
    public private(set) lazy var readers: [Int: [Int]] = {
        var r: [Int: [Int]] = [:]
        for (i, c) in cells.enumerated() { for n in Set(c.ins) { r[n, default: []].append(i) } }
        return r
    }()
    lazy var sourceNets: Set<Int> = Set(topPins.filter { !$0.out }.flatMap { $0.nets } + [const0, const1])
    public private(set) lazy var regCells: [Int] = cells.indices.filter { cells[$0].leaf.isReg }

    /// Pins of a register cell by role: clock (negedge or 'all' in an edge block), async (posedge), data (the rest)
    func roles(_ c: Cell) -> (clock: Set<Int>, async: Set<Int>) {
        var ck = Set<Int>(), asy = Set<Int>()
        for a in c.leaf.always where !a.level {
            for e in a.edges { if e.edge == "posedge" { asy.insert(e.v) } else { ck.insert(e.v) } }
        }
        return (ck, asy)
    }
    func pinNets(_ c: Cell, _ vars: Set<Int>) -> [Int] {
        c.leaf.inBits.enumerated().filter { vars.contains($0.element.v) }.map { c.ins[$0.offset] }
    }

    /// Topological order of the combinational cells (register outputs and top inputs are sources); the cells left
    /// over are on combinational loops.
    public private(set) lazy var order: (cells: [Int], level: [Int: Int], loops: [Int]) = {
        var indeg = [Int](repeating: 0, count: cells.count), level: [Int: Int] = [:]
        let comb = cells.indices.filter { !cells[$0].leaf.isReg }
        for i in comb {
            for n in Set(cells[i].ins) { indeg[i] += (drivers[n] ?? []).filter { !cells[$0].leaf.isReg }.count }
        }
        var q = comb.filter { indeg[$0] == 0 }, out: [Int] = [], h = 0
        for i in q { level[i] = 0 }
        while h < q.count {
            let i = q[h]; h += 1; out.append(i)
            for n in Set(cells[i].outs) {
                for r in readers[n] ?? [] where !cells[r].leaf.isReg {
                    level[r] = max(level[r] ?? 0, level[i]! + 1)
                    indeg[r] -= 1
                    if indeg[r] == 0 { q.append(r) }
                }
            }
        }
        let done = Set(out)
        return (out, level, comb.filter { !done.contains($0) })
    }()

    /// The top inputs and register outputs a net depends on, through combinational cells
    func sources(of net: Int) -> Set<String> {
        var seen = Set<Int>(), stack = [net], r = Set<String>()
        while let n = stack.popLast() {
            if !seen.insert(n).inserted { continue }
            if sourceNets.contains(n) { r.insert(name(n)); continue }
            for d in drivers[n] ?? [] {
                if cells[d].leaf.isReg { r.insert("register " + cells[d].module); continue }
                stack += cells[d].ins.filter { !(name($0) == "VDD" || name($0) == "VSS") }
            }
        }
        return r
    }

    /// Plan step 3 (a-d). Returns the report lines and the number of errors.
    public func structuralChecks() -> (lines: [String], errors: Int) {
        var L: [String] = [], err = 0
        L.append("cells \(cells.count): combinational \(cells.count - regCells.count), registers \(regCells.count); nets \(Set(uf.indices.map { find($0) }).count)")
        if !implicitNets.isEmpty { L.append("implicit (undeclared) nets: \(implicitNets.prefix(10))"); err += implicitNets.count }
        // 3a one driver per bit
        var multi: [String] = [], bad: [String] = []
        for (n, ds) in drivers.sorted(by: { $0.key < $1.key }) {
            if sourceNets.contains(n) { bad.append("\(name(n)): top input also driven by \(cells[ds[0]].path)"); continue }
            guard ds.count > 1 else { continue }
            let same = ds.allSatisfy { cells[$0].module == cells[ds[0]].module && cells[$0].ins == cells[ds[0]].ins }
            if same { multi.append(name(n)) } else { bad.append("\(name(n)): drivers \(ds.map { cells[$0].path })") }
        }
        L.append("3a one driver per bit: \(bad.count) errors; identical parallel drivers on \(multi.count) bits: \(multi.prefix(8))")
        L += bad.prefix(20).map { "   " + $0 }; err += bad.count
        // 3b every bit read has a driver
        var undriven: [String] = []
        for (i, c) in cells.enumerated() {
            for (k, n) in c.ins.enumerated() where drivers[n] == nil && !sourceNets.contains(n) {
                undriven.append("\(c.path).\(c.leaf.vars[c.leaf.inBits[k].v].name) <- \(name(n))"); _ = i
            }
        }
        for p in topPins where p.out { for n in p.nets where drivers[n] == nil && !sourceNets.contains(n) { undriven.append("output \(name(n))") } }
        let unread = Set(drivers.keys).subtracting(readers.keys).subtracting(topPins.filter { $0.out }.flatMap { $0.nets })
        L.append("3b undriven inputs: \(undriven.count) errors; driven bits never read: \(unread.count)")
        L += undriven.prefix(20).map { "   " + $0 }; err += undriven.count
        // 3c loops
        L.append("3c combinational loops: \(order.loops.count) cells not ordered" + (order.loops.isEmpty ? "" : ": \(order.loops.prefix(10).map { cells[$0].path })"))
        err += order.loops.count
        // 3d reset / init source of every register
        var bySrc: [String: Int] = [:], noInit: [String] = []
        for i in regCells {
            let (_, asy) = roles(cells[i])
            let src = Set(pinNets(cells[i], asy).flatMap { sources(of: $0) })
            let key = src.isEmpty ? "none" : src.sorted().joined(separator: ",")
            bySrc["\(cells[i].module) reset/init from \(key)", default: 0] += 1
            if !src.contains(where: { $0.hasPrefix("INIT") }) { noInit.append(cells[i].path) }
        }
        L.append("3d register reset/init sources:")
        L += bySrc.sorted { $0.key < $1.key }.map { "   \($0.value) x \($0.key)" }
        if !noInit.isEmpty { L.append("   registers not reached by INIT/INITK: \(noInit.count): \(noInit.prefix(8))") }
        var byClk: [String: Int] = [:]
        for i in regCells {
            let (ck, _) = roles(cells[i])
            let src = Set(pinNets(cells[i], ck).flatMap { sources(of: $0) })
            byClk["\(cells[i].module) clock from \(src.sorted().joined(separator: ","))", default: 0] += 1
        }
        L.append("   register clock sources:")
        L += byClk.sorted { $0.key < $1.key }.map { "   \($0.value) x \($0.key)" }
        return (L, err)
    }

    // MARK: - Static timing (plan step 2)

    /// Arrival time (ps) of every net from the falling CLK edge at 0: combinational cells add their YAML delay;
    /// a register output arrives at its clock pin's arrival plus clock-to-Q (not in the YAML: 0).
    public func timing(per: Int) -> [String] {
        var arr: [Int: Double] = [:], from: [Int: Int] = [:]
        for n in sourceNets { arr[n] = 0 }
        var dep = [[Int]](repeating: [], count: cells.count)     // nets each cell waits for
        for (i, c) in cells.enumerated() {
            dep[i] = c.leaf.isReg ? pinNets(c, roles(c).clock) : Array(Set(c.ins))
        }
        var pending = [Int](repeating: 0, count: cells.count), waiting: [Int: [Int]] = [:]
        for i in cells.indices {
            let need = dep[i].filter { !sourceNets.contains($0) && drivers[$0] != nil }
            pending[i] = need.count
            for n in need { waiting[n, default: []].append(i) }
        }
        var netsLeft: [Int: Int] = [:]
        for (n, ds) in drivers { netsLeft[n] = ds.count }
        var q = cells.indices.filter { pending[$0] == 0 }, h = 0
        while h < q.count {
            let i = q[h]; h += 1
            let c = cells[i]
            let t0 = dep[i].map { arr[$0] ?? 0 }.max() ?? 0
            let worst = dep[i].max { (arr[$0] ?? 0) < (arr[$1] ?? 0) }
            let t = t0 + c.leaf.delay
            for n in c.outs {
                if t >= (arr[n] ?? -1) { arr[n] = t; from[n] = worst ?? -1 }
                netsLeft[n]! -= 1
                if netsLeft[n] == 0 { for r in waiting[n] ?? [] { pending[r] -= 1; if pending[r] == 0 { q.append(r) } } }
            }
        }
        var L: [String] = []
        let unreached = cells.indices.filter { pending[$0] > 0 }
        if !unreached.isEmpty { L.append("timing: \(unreached.count) cells not reached (clock/data loop): \(unreached.prefix(5).map { cells[$0].path })") }
        let longest = arr.max { $0.value < $1.value }!
        func depth(_ n: Int) -> Int { var d = 0, x = n; while let f = from[x], f >= 0, d < 10_000 { d += 1; x = f }; return d }
        L.append("longest arrival: \(name(longest.key)) at \(String(format: "%.1f", longest.value)) ps (\(depth(longest.key)) cells deep)")
        var ri: [(String, Double, Double)] = []
        for i in regCells {
            let c = cells[i], (ck, asy) = roles(c)
            let dvars = Set(c.leaf.inBits.map { $0.v }).subtracting(ck).subtracting(asy).filter { !["VDD", "VSS"].contains(c.leaf.vars[$0].name) }
            let da = pinNets(c, dvars).map { arr[$0] ?? 0 }.max() ?? 0
            let ca = pinNets(c, ck).map { arr[$0] ?? 0 }.max() ?? 0
            ri.append((c.path, da, ca))
        }
        ri.sort { $0.1 > $1.1 }
        L.append("latest register data inputs (arrival from CLK fall; clock = arrival at its clock pin; slack = PER \(per) - arrival):")
        L += ri.prefix(10).map { "   \($0.0): data \(String(format: "%.1f", $0.1)), clock \(String(format: "%.1f", $0.2)), slack \(String(format: "%.1f", Double(per) - $0.1))" }
        // arrival range of each top-level bus (names without a dot)
        var bus: [String: (Double, Double)] = [:]
        for (n, t) in arr {
            let nm = name(n)
            guard nm.hasPrefix(top + "."), nm.dropFirst(top.count + 1).filter({ $0 == "." }).isEmpty else { continue }
            let b = String(nm.dropFirst(top.count + 1).split(separator: "[")[0])
            let r = bus[b] ?? (t, t); bus[b] = (min(r.0, t), max(r.1, t))
        }
        L.append("top-level bus arrivals (ps): " + bus.sorted { $0.value.1 < $1.value.1 }.map { "\($0.key) \(Int($0.value.0))-\(Int($0.value.1))" }.joined(separator: "; "))
        return L
    }

    // MARK: - Cycle-based run (plan step 1d)

    public var vals: [UInt8] = []
    var env: [[Int]] = []               // per register cell
    var prevPins: [[Int]] = []
    public var t = 0
    public var period = 0
    public var failure: String?

    func pinValue(_ c: Cell, _ v: Int, _ src: [UInt8]) -> Int {
        var r = 0
        for (k, ib) in c.leaf.inBits.enumerated() where ib.v == v { r |= Int(src[c.ins[k]]) << ib.b }
        return r
    }
    func inputPinVars(_ c: Cell) -> [Int] { c.leaf.pins.filter { !$0.out }.map { $0.v } }

    public func setInput(_ name: String, _ value: Int) {
        guard let p = topPins.first(where: { $0.name == name }) else { fatalError("BitNetlist: no input \(name)") }
        for (k, n) in p.nets.enumerated() { vals[n] = UInt8((value >> k) & 1) }
    }
    public func output(_ name: String) -> Int {
        let p = topPins.first { $0.name == name }!
        return p.nets.enumerated().reduce(0) { $0 | (Int(vals[$1.element]) << $1.offset) }
    }

    func evalComb() -> Bool {
        for i in order.cells {
            let c = cells[i]
            var k = 0
            for (j, n) in c.ins.enumerated() { k |= Int(vals[n]) << j }
            let r = c.leaf.table[k]
            if r < 0 {
                let pins = c.ins.enumerated().map { "\(c.leaf.vars[c.leaf.inBits[$0.offset].v].name)=\(vals[$0.element])" }
                failure = "period \(period): \(c.path) (\(c.module)) output undefined (tri-state: no select or two active), inputs \(pins.joined(separator: " "))"
                return false
            }
            for (j, n) in c.outs.enumerated() { vals[n] = UInt8((r >> j) & 1) }
        }
        return true
    }

    /// A register cell after its pins changed: clock-edge blocks run with the data pins of `snap` (just before the
    /// CLK edge), asynchronous (posedge) pins act with current values. Returns whether an output changed.
    func procReg(_ i: Int, _ snap: [UInt8]) -> Bool {
        let c = cells[i], L = c.leaf
        let pv = inputPinVars(c)
        let cur = pv.map { pinValue(c, $0, vals) }
        if cur == prevPins[i] { return false }
        let old = prevPins[i]
        var e = env[i]
        func val(_ v: Int, _ a: [Int]) -> Int { a[pv.firstIndex(of: v)!] }
        for al in L.always where !al.level {
            let clk = al.edges.contains { ed in
                let o = val(ed.v, old) & 1, n = val(ed.v, cur) & 1
                switch ed.edge { case "negedge": return o == 1 && n == 0; case "all": return o != n; default: return false }
            }
            let asyncHigh = al.edges.contains { $0.edge == "posedge" && val($0.v, cur) & 1 == 1 }
            if clk {
                var e2 = e
                let trig = Set(al.edges.filter { $0.edge != "posedge" }.map { $0.v })   // clock pins; async pins as before the edge (Struct)
                for v in pv { e2[v] = trig.contains(v) ? val(v, cur) : pinValue(c, v, snap) }
                L.settleInternal(&e2, t)
                var nba: [(Int, Int?, Int)] = []
                L.exec(al.body, &e2, &nba, t)
                for v in L.vars.indices where !pv.contains(v) { e[v] = e2[v] }
                for (v, b, x) in nba { L.write(&e, v, b, x) }
            }
            if asyncHigh {
                for v in pv { e[v] = val(v, cur) }
                L.settleInternal(&e, t)
                var nba: [(Int, Int?, Int)] = []
                L.exec(al.body, &e, &nba, t)
                for (v, b, x) in nba { L.write(&e, v, b, x) }
            }
        }
        for v in pv { e[v] = val(v, cur) }
        L.settleInternal(&e, t)
        env[i] = e; prevPins[i] = cur
        var changed = false
        for (k, ob) in L.outBits.enumerated() {
            let x = UInt8((e[ob.v] >> ob.b) & 1)
            if vals[c.outs[k]] != x { vals[c.outs[k]] = x; changed = true }
        }
        return changed
    }

    /// Re-evaluate logic and registers until nothing changes
    func settle(_ snap: [UInt8]) -> Bool {
        let regs = regCells
        for _ in 0..<50 {
            if !evalComb() { return false }
            var changed = false
            for i in regs where procReg(i, snap) { changed = true }
            if !changed { return true }
        }
        failure = "period \(period): logic did not settle in 50 passes"
        return false
    }

    /// Power-up with the inputs of period 0 (Struct: DG_DX_4X2 at D0 etc., by the cells' initial blocks), CLK low
    public func start(_ inputs: [String: Int]) -> Bool {
        vals = [UInt8](repeating: 0, count: uf.count)
        vals[const1] = 1
        setInput("VDD", 1); setInput("VSS", 0)
        if topPins.contains(where: { $0.name == "CLK" }) { setInput("CLK", 0) }
        for (k, v) in inputs { setInput(k, v) }
        period = 0; t = 0; failure = nil
        guard evalComb() else { return false }
        let regs = regCells
        env = cells.map { [Int](repeating: 0, count: $0.leaf.vars.count) }
        prevPins = cells.map { inputPinVars($0).map { _ in 0 } }
        for i in regs {
            let c = cells[i], L = c.leaf
            for v in inputPinVars(c) { env[i][v] = pinValue(c, v, vals) }
            var nba: [(Int, Int?, Int)] = []
            L.exec(L.initial, &env[i], &nba, 0)
            for (v, b, x) in nba { L.write(&env[i], v, b, x) }
            L.settleInternal(&env[i], 0)
            for (k, ob) in L.outBits.enumerated() { vals[c.outs[k]] = UInt8((env[i][ob.v] >> ob.b) & 1) }
        }
        t = 1_000_000        // past INIT_TIME (100 ps): the `$time < INIT_TIME` branches are inactive from now on
        guard settle(vals) else { return false }
        return clockRise()
    }
    func clockRise() -> Bool {
        guard topPins.contains(where: { $0.name == "CLK" }) else { return true }
        let snap = vals
        setInput("CLK", 1)
        return settle(snap)
    }
    /// One more period: CLK falls (registers load from the values just before), the period's inputs are applied,
    /// the logic settles, CLK rises (registers on its complement load), the logic settles again.
    public func step(_ inputs: [String: Int]) -> Bool {
        period += 1
        let snap = vals
        setInput("CLK", 0)
        for (k, v) in inputs { setInput(k, v) }
        guard settle(snap) else { return false }
        return clockRise()
    }

    /// The input bits of every register cell, as "path.PIN[b]" -> value (plan step 5's expected values)
    public func registerInputs() -> [(cell: Int, pin: String, net: Int, value: UInt8)] {
        regCells.flatMap { i in
            cells[i].leaf.inBits.enumerated().map { k, ib in
                (i, cells[i].leaf.vars[ib.v].name + (cells[i].leaf.vars[ib.v].width > 1 ? "[\(ib.b)]" : ""), cells[i].ins[k], vals[cells[i].ins[k]])
            }
        }
    }
}

// MARK: - Runs (Examples/LdiRsntr4 --bitnet ...)

extension BitNetlist {
    /// Steps 2-4 report for a cell: structural checks, timing, order written to `orderFile`
    public static func report(_ cell: String, orderFile: URL?) -> Int {
        let t0 = Date()
        let b = BitNetlist(top: cell)
        print("BitNetlist \(cell): flattened in \(String(format: "%.1f", Date().timeIntervalSince(t0))) s")
        let (lines, err) = b.structuralChecks()
        lines.forEach { print($0) }
        b.timing(per: LdiRsntr4.benchPer).forEach { print($0) }
        if let f = orderFile {
            let text = b.order.cells.map { "\(b.order.level[$0]!) \(b.cells[$0].path) \(b.cells[$0].module)" }.joined(separator: "\n") + "\n"
            try? text.write(to: f, atomically: true, encoding: .utf8)
            print("order: \(b.order.cells.count) combinational cells, \((b.order.level.values.max() ?? 0) + 1) levels, written to \(f.path)")
        }
        print("structural errors: \(err)")
        return err
    }

    /// Step 1e (a): KM_CS_MULT4 alone, D = table(K), n seeded random SIG: sx(S + C, 28) == mult24(table(K), SIG, 4)
    public static func checkMult(K: Int, n: Int, seed: UInt64 = 1) -> Int {
        let b = BitNetlist(top: "KM_CS_MULT4")
        let e = LdiRsntr4.table(K)
        var rng = SplitMix64(seed: seed), bad = 0
        let dPin = b.topPins.first { $0.name == "D" }!
        for i in 0..<n {
            let sig = i == 0 ? 1 << 22 : Int(rng.next() & UInt64(LdiRsntr4.M24))
            if i == 0 {
                guard b.start(["SIG": sig]) else { print(b.failure ?? "start failed"); return 1 }
                for (k, net) in dPin.nets.enumerated() { b.vals[net] = UInt8((e[k / 24] >> (k % 24)) & 1) }
            }
            b.setInput("SIG", sig)
            guard b.evalComb() else { print(b.failure!); return 1 }
            let got = LdiRsntr4.sx(b.output("S") + b.output("C"), 28), want = LdiRsntr4.mult24(e, sig, 4)
            if got != want { bad += 1; if bad <= 5 { print("SIG \(sig): got \(got), mult24 \(want)") } }
        }
        print("BitNetlist KM_CS_MULT4, K = \(K), \(n) SIG: \(bad) differences")
        return bad
    }

    /// Struct's input sequence for the SimLib bench (check_ldi_rsntr4.py): period 0 the init pin high, then the
    /// preamble, then n periods of the fixed inputs alone
    public static func benchSequence(n: Int) -> (seq: [[String: Int]], P: Int, fx: [String: Int]) {
        let cell = LdiRsntr4.loadYaml(LdiRsntr4.simlib.appendingPathComponent("dsp/cmplx/ldi_rsntr4.yml"))
        let b = cell["bench"] as! [String: Any]
        let fx = b["fixed"] as! [String: Int], pre = b["preamble"] as? [[String: Int]] ?? []
        let ini = b["init"] as! String
        let names = (cell["inputs"] as! [[String: Any]]).map { $0["name"] as! String }.filter { $0 != "CLK" }
        let full = { (d: [String: Int]) in Dictionary(uniqueKeysWithValues: names.map { ($0, d[$0] ?? 0) }) }
        let seq = [full(fx.merging([ini: 1]) { $1 })] + pre.map { full(fx.merging($0) { $1 }) } + Array(repeating: full(fx), count: n)
        return (seq, pre.count, fx)
    }

    /// Step 1e (b): the cycle-based LDI_RSNTR4 against v2g, as check_ldi_rsntr4.py
    public static func checkCycle(_ n: Int) -> Int {
        let t0 = Date()
        let b = BitNetlist(top: "LDI_RSNTR4")
        let (seq, P, fx) = benchSequence(n: n)
        var res: [(Int, Int)] = []
        var ok = b.start(seq[0])
        if ok { res.append((LdiRsntr4.sx(b.output("XR"), 24), LdiRsntr4.sx(b.output("XQ"), 24))) }
        for inp in seq.dropFirst() where ok {
            ok = b.step(inp)
            res.append((LdiRsntr4.sx(b.output("XR"), 24), LdiRsntr4.sx(b.output("XQ"), 24)))
        }
        if let f = b.failure { print("stopped: \(f)") }
        let got = res.count > P + 1 ? Array(res[(P + 1)...]) : []
        let r = LdiRsntr4.v2g(fx["KCOEF"]!, fx["CCOEF"]!, got.count, LdiRsntr4.sx(fx["O0_ST"]!, 24), LdiRsntr4.sx(fx["O1_ST"]!, 24), 4)
        let bad = got.indices.filter { $0 >= 1 && got[$0] != (r.XR[$0], r.XQ[$0]) }
        print("BitNetlist LDI_RSNTR4 cycle-based: periods \(got.count) differences \(bad.count) first \(Array(bad.prefix(5))) seconds \(String(format: "%.1f", Date().timeIntervalSince(t0)))")
        print("first 4 got \(got.prefix(4).map { "(\($0.0), \($0.1))" }.joined(separator: ", "))")
        print("first 4 ref \((0..<min(4, got.count)).map { "(\(r.XR[$0]), \(r.XQ[$0]))" }.joined(separator: ", "))")
        return bad.count + (b.failure == nil ? 0 : 1)
    }
}

// MARK: - The timed simulator checked against the reference (plan steps 3e, 4b, 5)

extension BitNetlist {
    /// The simulator's leaf circuit of every cell, by instance path (nil: not found)
    func simLeaves(_ top: Circuit) -> [Circuit?] {
        var byPath: [String: Circuit] = [:]
        func walk(_ c: Circuit, _ p: String) {
            byPath[p] = c
            for ch in c.vCircs + c.cCircs { walk(ch, p + "." + ch.name) }
        }
        walk(top, self.top)
        return cells.map { byPath[$0.path] }
    }
    /// Pin bits of cell i: (label, reference net, simulator node index, bit); VDD/VSS left out
    func pinBits(_ i: Int, _ leaf: Circuit) -> [(label: String, net: Int, node: Int?, bit: Int)] {
        let c = cells[i], L = c.leaf
        var r: [(String, Int, Int?, Int)] = []
        for (k, ib) in L.inBits.enumerated() + L.outBits.enumerated().map({ ($0.offset + 100_000, $0.element) }) {
            let nm = L.vars[ib.v].name
            if nm == "VDD" || nm == "VSS" { continue }
            let net = k >= 100_000 ? c.outs[k - 100_000] : c.ins[k]
            r.append((L.vars[ib.v].width > 1 ? "\(nm)[\(ib.b)]" : nm, net, leaf.nodeLU[nm], ib.b))
        }
        return r
    }

    /// Plan step 5: the timed gate-level LDI_RSNTR4 under the bench stimulus, compared at the middle of every
    /// period (after the rising edge, before the falling edge) with the cycle-based reference, every pin bit of
    /// every cell. Stops at the first period with a difference and reports the first differing cell in the
    /// evaluation order and the register inputs that differ. Returns the number of differing periods (0 or 1).
    public static func checkTimed(_ n: Int) -> Int {
        let t0 = Date()
        let ref = BitNetlist(top: "LDI_RSNTR4")
        let (seq, P, _) = benchSequence(n: n)
        let cellY = LdiRsntr4.loadYaml(LdiRsntr4.simlib.appendingPathComponent("dsp/cmplx/ldi_rsntr4.yml"))
        let (spec, _) = LdiRsntr4.benchSpec(cellY, nRun: n)
        guard let circ = genCirc("LDI_RSNTR4") else { preconditionFailure("cannot build LDI_RSNTR4") }
        circ.name = "LDI_RSNTR4"
        Glbls.topCircuit = circ
        // step 3e: every cell found in the simulator, with its pins
        let leaves = ref.simLeaves(circ)
        let missing = ref.cells.indices.filter { leaves[$0] == nil }
        var bits: [[(label: String, net: Int, node: Int?, bit: Int)]] = Array(repeating: [], count: ref.cells.count)
        var noPin: [String] = []
        for i in ref.cells.indices {
            guard let lf = leaves[i] else { continue }
            bits[i] = ref.pinBits(i, lf)
            for b in bits[i] where b.node == nil { noPin.append("\(ref.cells[i].path).\(b.label)") }
        }
        print("3e: \(ref.cells.count) cells; not found in the simulator: \(missing.count) \(missing.prefix(5).map { ref.cells[$0].path }); pins not found: \(noPin.count) \(noPin.prefix(5))")
        // step 4b (partial): simulator circuits whose own sort found a loop (bus-level sort)
        var loopy: [String] = []
        func walk(_ c: Circuit, _ p: String) { if c.hasLoop { loopy.append(p) }; for ch in c.vCircs + c.cCircs { walk(ch, p + "." + ch.name) } }
        walk(circ, "LDI_RSNTR4")
        let loopMods = Dictionary(grouping: loopy, by: { _ in "" })[""]?.count ?? 0
        print("4b: simulator circuits flagged hasLoop by their sort: \(loopMods) \(loopy.prefix(6))")
        guard missing.isEmpty && noPin.isEmpty else { print("stopped: the simulator's circuit differs from the YAML (3e)"); return 1 }
        let combOrder = ref.order.cells, regs = ref.regCells
        var bad = 0, checked = 0
        let ok0 = ref.start(seq[0])
        guard ok0 else { print("reference stopped: \(ref.failure ?? "")"); return 1 }
        _ = simCircuit(circ, per: LdiRsntr4.benchPer, finishTm: spec.finishTm, tmSpcs: LdiRsntr4.tmSpcs(spec), onPeriod: { _ in
            Glbls.nodeChngs.removeAll(keepingCapacity: true)
            Glbls.allChngs.removeAll(keepingCapacity: true)
        }, onHalf: { k in
            guard k < seq.count else { return false }
            if k % 100 == 0 {   // progress line for the run's monitor
                FileHandle.standardError.write(Data("period \(k) of \(seq.count), \(String(format: "%.1f", Date().timeIntervalSince(t0))) s, no differences so far\n".utf8))
            }
            if k > 0 { guard ref.step(seq[k]) else { print("reference stopped: \(ref.failure ?? "")"); bad = 1; return false } }
            func diff(_ i: Int) -> [String] {
                bits[i].compactMap { b in
                    let s = (circ.nodes.isEmpty ? 0 : 0) + ((leaves[i]!.nodes[b.node!].node.value >> b.bit) & 1)
                    let r = Int(ref.vals[b.net])
                    return s == r ? nil : "\(b.label) sim \(s) ref \(r)"
                }
            }
            var firstComb: (Int, [String])? = nil
            for i in combOrder { let d = diff(i); if !d.isEmpty { firstComb = (i, d); break } }
            var regBad: [String] = []
            for i in regs { let d = diff(i); if !d.isEmpty { regBad.append("\(ref.cells[i].path) (\(ref.cells[i].module)): \(d.joined(separator: ", "))") } }
            checked = k + 1
            if firstComb == nil && regBad.isEmpty { return true }
            bad = 1
            let ph = k == 0 ? "init" : (k <= P ? "preamble \(k)" : "run \(k - P - 1)")
            print("period \(k) (\(ph)), mid-period after the rising edge: the simulator differs from the reference")
            if let (i, d) = firstComb {
                let c = ref.cells[i]
                print("  first differing gate in evaluation order (level \(ref.order.level[i]!)): \(c.path) (\(c.module)): \(d.joined(separator: ", "))")
                let ins = bits[i].map { b in "\(b.label)=\(ref.vals[b.net])/\((leaves[i]!.nodes[b.node!].node.value >> b.bit) & 1) [\(ref.name(b.net))]" }
                print("  its pins (reference/simulator [net]): \(ins.joined(separator: " "))")
                // the simulator's value at every name of each differing input net, along the hierarchy
                var byPath: [String: Circuit] = [:]
                func walk2(_ c: Circuit, _ p: String) { byPath[p] = c; for ch in c.vCircs + c.cCircs { walk2(ch, p + "." + ch.name) } }
                walk2(circ, "LDI_RSNTR4")
                for b in bits[i] where Int(ref.vals[b.net]) != (leaves[i]!.nodes[b.node!].node.value >> b.bit) & 1 {
                    let root = ref.find(b.net)
                    let names = ref.netName.indices.filter { ref.find($0) == root }.map { ref.netName[$0] }
                    let vals = names.map { nm -> String in
                        var base = nm, bit = 0
                        if let o = nm.lastIndex(of: "["), nm.hasSuffix("]") { bit = Int(nm[nm.index(after: o)..<nm.index(before: nm.endIndex)]) ?? 0; base = String(nm[..<o]) }
                        guard let dot = base.lastIndex(of: ".") else { return "\(nm)=?" }
                        let cp = String(base[..<dot]), nd = String(base[base.index(after: dot)...])
                        guard let c = byPath[cp], let k = c.nodeLU[nd], k < c.nodes.count else { return "\(nm)=(no node)" }
                        return "\(nm)=\((c.nodes[k].node.value >> bit) & 1)@\(c.nodes[k].updTm)"
                    }
                    print("  net of \(b.label) in the simulator (value@updTm): \(vals.joined(separator: " "))")
                }
                // evaluation order of the parent level: each component's position, and nodes written by more than one
                // component (the sort counts one driver per node but releases a sink once per writer)
                let parts = c.path.split(separator: ".").map(String.init)
                for depth in stride(from: parts.count - 1, through: 1, by: -1) {
                    guard let pc = byPath[parts[0..<depth].joined(separator: ".")] else { continue }
                    func label(_ r: CmpRef) -> String {
                        switch r.kind {
                        case .vCirc, .cCirc: return pc.cCircs[r.index].name
                        case .aCirc: return "gate \(r.index)"
                        case .sCirc: return "reg \(r.index)"
                        case .assgnBlk: return "assign->" + pc.assgnBlkWrites[r.index].map { pc.nodes[$0].name }.joined(separator: ",")
                        default: return "\(r.kind) \(r.index)"
                        }
                    }
                    var writers: [Int: [String]] = [:]
                    for r in pc.cmpRefs {
                        var w: [Int] = []
                        switch r.kind {
                        case .aCirc: w = pc.aCircs[r.index].outs
                        case .vCirc, .cCirc: w = pc.cCircs[r.index].oPrts.map { $0.extlIndx }
                        case .assgnBlk: w = pc.assgnBlkWrites[r.index]
                        default: break
                        }
                        for n in Set(w) where n < pc.nodes.count { writers[n, default: []].append(label(r)) }
                    }
                    let multi = writers.filter { $0.value.count > 1 && !pc.nodes[$0.key].nodeSinks.isEmpty }
                    print("  level \(parts[0..<depth].joined(separator: ".")) (\(pc.module)): evaluation order \(pc.evalOrder.enumerated().map { "\($0.offset):\(label($0.element))" }.joined(separator: " "))")
                    print("    nodes with several writers and sinks: \(multi.map { "\(pc.nodes[$0.key].name) by \($0.value) (counted driver \(label(pc.nodes[$0.key].nodeDrvr)))" }.prefix(12).joined(separator: "; "))")
                    if depth <= parts.count - 2 { break }
                }
            }
            print("  register cells with differing pins: \(regBad.count)")
            regBad.prefix(10).forEach { print("    " + $0) }
            return false
        })
        print("BitNetlist timed check: \(checked) periods compared, \(bad == 0 ? "no differences" : "stopped at the first difference"), \(String(format: "%.1f", Date().timeIntervalSince(t0))) s")
        return bad
    }
}
