import Foundation
import Yams
import SharedTypes

extension Dictionary {
    func get(_ key: Key, default defaultValue: @autoclosure () -> Value) -> Value {
        return self[key] ?? defaultValue()
    }
}

enum CircuitError: Error {
    case missingCircs
    case notAnArray
}

extension Dictionary where Key == String, Value == Int {
    func lu(for name: String) -> Int {
        guard let idx = self[name] else {
            preconditionFailure("Missing node '\(name)' in nodeLU")
        }
        return idx
    }
}

/*
public enum BinOp: Codable {
    case arith(BinArithOp)
    case logic(BinLgcOp)
}

public enum UnryOp: String, Codable {
    case plus = "+"
    case minus = "-"
    case lgcnot = "!"
    case not = "~"
    case and = "&"
    case nand = "~&"
    case or = "|"
    case nor = "~|"
    case xor = "^"
    case xnor = "~^"
}

public enum Opr: Codable {
    case bin(BinOp)
    case unary(UnryOp)
    case cmpr(CmprOpr)
}

public indirect enum Expr: Codable {
    case int(Int)
    case real(Double)
    case node(String)
    case binary(lhs: Expr, op: BinOp, rhs: Expr)
    case unary(op: UnryOp, rhs: Expr)
}

public indirect enum CmprExpr: Codable {
    case node(String)
    case binary(lhs: Expr, op: BinOp, rhs: Expr)
    case unary(op: UnryOp, rhs: Expr)
}

public enum StmntEnum : Codable {
    case dost(DoStmnt)
    case whlst(WhlStmnt)
    case assgnst(AssgnStmnt)
    case concatst(ConcatStmnt)
    case spcfyst(SpcfyStmnt)
    case blckst(BlckStmnt)
    case noblckst(NonblckStmnt)
}

public struct Statement : Codable {
    public let stmnt: StmntEnum
}

*/

/*
public enum StmntEnum : Codable {
    case dost(DoStmnt)
    case whlst(WhlStmnt)
    case assgnst(AssgnStmnt)
    case concatst(ConcatStmnt)
    case spcfyst(SpcfyStmnt)
    case blckst(BlckStmnt)
    case noblckst(NonblckStmnt)
}

public struct Statement : Codable {
    public let stmnt: StmntEnum
}

public struct Block : Codable {
    public let stmnts: [Statement]
}
*/

struct AppConfig: Codable {
    struct Project: Codable {
        let name: String
        let buildDir: String
        let docsDir: String
    }

    struct Paths: Codable {
        let sources: String
        let scripts: String
        let artifacts: String
    }

    let project: Project
    let paths: Paths
}

public enum Kind: String, Sendable, Hashable {
    case inv, buf, and, nand, or, nor, exor, exnor, a_bc, ab_ac, ab_ac_bc, jkq, diclq,
        faddr, haddr, reg, seg, join, custom
}

public enum RegTyp: Int, Sendable, Hashable {
    case dpf=0, dpr=1, dnf=2, dnr=3, d0pf=4, d0pr=5, d0nf=6, d0nr=7
}

public enum NdKind: Equatable {
    case simple
    case slice
}

public enum SEdge {
    case rise
    case fall
}

public struct Sens {
    public let port: String
    public let edge: SEdge
}

public struct SensWatch: Hashable {
    public let node: Int
    public var value: Int
    public let edge: Edge
    public let alwysIndx: Int
}

public struct Delay {
    public let fixed: Int
    public let outcap: Int
}

public enum ParmEnum: Equatable {
    case int(Int)
    case real(Double)
    case str(String)
}

public struct Parm: Equatable {
    public let name: String
    public let value: ParmEnum

    public init(name: String, value: ParmEnum) {
        self.name = name
        self.value = value
    }
}

public struct ClockSpc {
    public let name: String
    public let initial: Int
    public let period: Int
    public let delay: Int
}

public struct TimeSpc {
    public let tm: Int
    public let vls: [(String, Int)]
}

public enum Signed {
    case unsgnd(Bool)
    case sgnd(Bool)
}

public enum BusElem {
    case bus(String)
    case bit((String, Int))
    case slc((String, Int, Int))
}

public typealias BusArray = [BusElem]

public typealias StrArray = [String]

public struct Sgmnt: Decodable {
    let node: String
    let width: (Int, Int)

    private enum CodingKeys: String, CodingKey {
        case node
        case width
    }

    // Memberwise init for your own use
    public init(node: String, width: (Int, Int)) {
        self.node = node
        self.width = width
    }

    // Decodable init for YAML
    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let node = try c.decode(String.self, forKey: .node)

        var arr = try c.nestedUnkeyedContainer(forKey: .width)
        let first  = try arr.decode(Int.self)
        let second = try arr.decode(Int.self)

        self.init(node: node, width: (first, second))
    }
}

public enum BusEnum {
    case node(NodeRef)
    case segmented(segments: [Sgmnt])
}

public enum NodeRef {
    case name(String)
    case supply(Int)
}

/*
public struct Port {
    let port: String
    let penum: BusEnum
}
*/

// A PortDef is only appropriate for a Circuit port as it's heavyweight
public struct PortDef: Decodable {
    public var port: String
    public var node: String
    public var nbits: Int
    public var intlIndx: Int
    public var extlIndx: Int
    // Non-nil when this output port drives a single bit of the parent's multi-bit node.
    // Propagation must merge only this bit rather than overwrite the whole node.
    public var extlBitIndex: Int?
    // Non-nil when this output port drives a multi-bit slice (e.g. "S[3:2]") of the
    // parent's wider node — as happens when sibling instances each drive a different
    // slice of the same bus (e.g. CLA2_0/CLA2_1 each driving half of CLA4's own S).
    // Propagation must merge only this range, shifted into place, not overwrite the
    // whole node.
    public var extlBitRange: (msb: Int, lsb: Int)?

    private enum CodingKeys: String, CodingKey {
        case port
        case node
        case nbits
        // no keys for intlIndx / extlIndx / extlBitIndex / extlBitRange → they stay internal
    }

    public init(
        port: String,
        node: String,
        nbits: Int = 1,
        intlIndx: Int = 1_000_000,
        extlIndx: Int = 1_000_000,
        extlBitIndex: Int? = nil,
        extlBitRange: (msb: Int, lsb: Int)? = nil
    ) {
        self.port = port
        self.node = node
        self.nbits = nbits
        self.intlIndx = intlIndx
        self.extlIndx = extlIndx
        self.extlBitIndex = extlBitIndex
        self.extlBitRange = extlBitRange
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)

        let port   = try c.decode(String.self, forKey: .port)
        let node   = try c.decode(String.self, forKey: .node)
        let nbits  = try c.decodeIfPresent(Int.self, forKey: .nbits) ?? 1

        // internal indices are *not* decoded from YAML
        self.port = port
        self.node = node
        self.nbits = nbits
        self.intlIndx = 1_000_000
        self.extlIndx = 1_000_000
        self.extlBitIndex = nil
        self.extlBitRange = nil
    }
}

public struct NodeDef {
    public let name: String
    public let nbits: Int
    public var capac: Int = 2

    public init(name: String, nbits: Int) {
        self.name = name
        self.nbits = nbits
    }
}

public enum NodeEnum {
    case name(String)
    case def(NodeDef)
}

public enum Port {
    case node(port: String, node: NodeRef)
    case segmented(port: String, segments: [Sgmnt])
    case arry(StrArray)
    case bus(BusArray)

    public var busCount: Int {

        switch self {
        case let .bus(busArray):
            return busArray.count
        case .node:
            return 1
        default:
            print("Not a .bus port")
            return 0
        }
    }

    public var segments: [Sgmnt] {
        guard case let .segmented(_, segments) = self else {
            preconditionFailure("Expected .segmented port")
        }
        return segments
    }

    public var nodeRef: NodeRef {
        guard case let .node(_, nodeRef) = self else {
            preconditionFailure("Expected .node port")
        }
        return nodeRef
    }

    public var names: [String] {
        guard case let .arry(arr) = self else {
            preconditionFailure("Expected .arry port")
        }
        return arr
    }

    public var segmentedInfo: (port: String, segments: [Sgmnt]) {
        guard case let .segmented(port, segments) = self else {
            preconditionFailure("Expected .segmented port")
        }
        return (port, segments)
    }

    public var nodeInfo: (port: String, node: NodeRef) {
        guard case let .node(port, nodeRef) = self else {
            preconditionFailure("Expected .node port")
        }
        return (port, nodeRef)
    }

}

public enum OutPort {
    case node(String)
    case arry(StrArray)
    case port(port: String, node: String)
}

public struct Param {
    let name: String
    let value: Int
}

public enum CmpType: Sendable {
    case none
    case aCirc
    case sCirc
    case vCirc
    case cCirc
    case iPrt
    case oPrt
    case assgnBlk
}

public struct Cmp {
    let name: String
    let kind: String
    let params: [Param]
    let inPorts: [Port]
    let outPorts: [OutPort]
    let delay: Int
}

public struct CmpRef: Sendable, Hashable {
    let kind: CmpType
    let index: Int
    public private(set) var sync: Bool = false
    static let none = CmpRef(kind: .none, index: 0)
} 

// Codable: fields already match the {circIndxs, nodeIndx, value, updTm,
// nbits, capac} shape run_sim_ui.py / vcd2swift.py expect from an
// iVerilog-produced Chngs.json entry (that side additionally carries an
// id_code key Swift's own consumers already treat as optional), so no
// custom key mapping is needed -- see WaveDisplay.swift's saveNodeChngs().
public struct NodeChng: Codable {
    public let circIndxs: [Int]
    public let nodeIndx: Int
    public let value: Int
    public let updTm: Int
    public let nbits: Int
    public let capac: Int
}

public struct VCDkey: Hashable, Sendable {
    let circIndxs: [Int]
    let nodeIndx: Int
}

public func makeCmpRefs(_ circ: Circuit) {
    for (i, _) in circ.aCircs.enumerated() {
        let ref = CmpRef(kind: .aCirc, index: i)

        if !circ.cmpRefs.contains(ref) {
            circ.cmpRefs.append(ref)
        }
        circ.refCnts[ref] = 0
    }
    for (i, _) in circ.sCircs.enumerated() {
        let ref = CmpRef(kind: .sCirc, index: i, sync: true)

        if !circ.cmpRefs.contains(ref) {
            circ.cmpRefs.append(ref)
        }
        circ.refCnts[ref] = 0
    }
    for (i, _) in circ.vCircs.enumerated() {
        let ref: CmpRef
        ref = CmpRef(kind: .vCirc, index: i, sync: circ.vCircs[i].sync)

        if !circ.cmpRefs.contains(ref) {
            circ.cmpRefs.append(ref)
        }
    }
    for (i, _) in circ.cCircs.enumerated() {
        let ref: CmpRef
        let sync = circ.cCircs[i].sync
        if circ.kind == "verilog" {
            ref = CmpRef(kind: .vCirc, index: i, sync: sync)
        } else {
            ref = CmpRef(kind: .cCirc, index: i, sync: sync)
        }

        if !circ.cmpRefs.contains(ref) {
            circ.cmpRefs.append(ref)
        }
        circ.refCnts[ref] = 0
    }

    for (i, prt) in circ.oPrts.enumerated() {
        let ref = CmpRef(kind: .oPrt, index: i)
        if !circ.cmpRefs.contains(ref) {
            circ.cmpRefs.append(ref)
            if !circ.nodes[prt.intlIndx].nodeSinks.contains(ref) {
                circ.nodes[prt.intlIndx].nodeSinks.append(ref)
            }
        }
        circ.refCnts[ref] = 0
    }

    for (i, _) in circ.assgnBlkWrites.enumerated() {
        let ref = CmpRef(kind: .assgnBlk, index: i)
        if !circ.cmpRefs.contains(ref) {
            circ.cmpRefs.append(ref)
        }
        circ.refCnts[ref] = 0
    }
}


/* getOutRefs returns the nodeSinks from the output nodes driven by ref
 *
 * - Parameter circ: The Circuit containing the CmpRef's
 * - Parameter ref: The CmpRef; return the CmpRef's being driven by ref
 *
 * - Returns: nodeSinks's from node driven by ref
 */
 public func getOutRefs(_ circ: Circuit, _ ref: CmpRef) -> [CmpRef] {
    var outRefs: [CmpRef] = []
    switch ref.kind {
    case .aCirc:
        let acirc = circ.aCircs[ref.index]
        for indx in acirc.outs {
            for rf in circ.nodes[indx].nodeSinks {
                outRefs.append(rf)
            }
        }
    case .sCirc:
        // A register's outputs count no ordering edge in initializeCmpCnts,
        // so they release none here (decrementing would take a count that
        // belongs to another driver of the sink).
        break
    case .vCirc, .cCirc:
        let child = circ.cCircs[ref.index]
        for prtDef in child.oPrts where circ.drivesOrdering(ref: ref, node: prtDef.extlIndx) {
            for rf in circ.nodes[prtDef.extlIndx].nodeSinks {
                outRefs.append(rf)
            }
        }
    case .oPrt:
        for prtDef in circ.oPrts {
            if !(circ.parent == nil) {
                outRefs.append(circ.parent!.nodes[prtDef.extlIndx].nodeDrvr)
            }
        }
    case .assgnBlk:
        for indx in circ.assgnBlkWrites[ref.index] {
            for rf in circ.nodes[indx].nodeSinks {
                outRefs.append(rf)
            }
        }
    default:
        preconditionFailure("Unexpected Failure")
    }
    return outRefs
}

/// The nodes a component writes that order its readers: gate outputs, a child's output ports with a combinational
/// path from its inputs (drivesOrdering), an assign block's left-hand sides. Registers and ports order nothing.
func orderingWrites(_ circ: Circuit, _ ref: CmpRef) -> [Int] {
    let w: [Int]
    switch ref.kind {
    case .aCirc: w = circ.aCircs[ref.index].outs
    case .vCirc, .cCirc: w = circ.cCircs[ref.index].oPrts.map { $0.extlIndx }.filter { circ.drivesOrdering(ref: ref, node: $0) }
    case .assgnBlk: w = circ.assgnBlkWrites[ref.index]
    default: w = []
    }
    return Array(Set(w.filter { $0 >= 0 && $0 < circ.nodes.count }))
}

public func sortCmpRefs(_ circ: Circuit) {
    // Kahn's algorithm on the (writer, reader) edges of initializeCmpCnts (designer, 2026-12-04, option 1):
    // each edge counted once and released once, so a reader waits for every writer of every node it reads.
    var h = 0
    while h < circ.sortArry.count {
        let ref = circ.sortArry[h]; h += 1
        circ.evalOrder.append(ref)
        for rf in circ.succRefs[ref] ?? [] {
            circ.refCnts[rf, default: 0] -= 1
            if circ.refCnts[rf] == 0 { circ.sortArry.append(rf) }
        }
    }
    circ.sortArry.removeAll()
}

/// The former sort (one driver per node, released once per writer); kept for reference, unused.
func sortCmpRefsOld(_ circ: Circuit) {
    while !circ.sortArry.isEmpty {
        let ref = circ.sortArry.removeFirst()
        if circ.evalOrder.contains(ref) { continue }
        circ.evalOrder.append(ref)
        let refs = getOutRefs(circ, ref)
        for rf in refs{
            if let count = circ.refCnts[rf], count > 0 {
                circ.refCnts[rf] = count - 1
            }
            if circ.refCnts[rf] == 0  && !circ.evalOrder.contains(rf) {
                circ.sortArry.append(rf)
            }
        }
    }
}

public func initializeCmpCnts(_ circ: Circuit) {
    // initialize circ.cmpRefs array so we can later iterate through it
    makeCmpRefs(circ)
    // The synchronous-design check: port-level dependencies, real loops
    // reported once per module (PortDeps.swift).
    _ = PortDeps.of(circ)

    for i in circ.nodes.indices {
        var nd = circ.nodes[i]
        let drvr = nd.nodeDrvr
        if (drvr.kind == .none) || (drvr.kind == .iPrt) || (drvr.kind == .sCirc) || (nd.nodeDrvr.index == -1) {
            continue
        }
        if (drvr.kind == .vCirc || drvr.kind == .cCirc) {
            if !circ.drivesOrdering(ref: drvr, node: i) {
                continue
            }
        }

        if let idx = circ.iPrts.firstIndex(where: { $0.port == nd.name }) {
            circ.iNods.append(idx)
            circ.nodes[i].nodeDrvr = CmpRef(kind: .iPrt, index: i)
            nd = circ.nodes[i]
        }

    }

    // Ordering edges (designer, 2026-12-04, option 1): one edge from every component that writes a node to every
    // component reading it, whatever node.nodeDrvr records (assign blocks and the other writers of a bus that
    // several cells drive bit by bit were missing, so readers ran before them).
    // components matched by kind and index (CmpRef equality also compares its sync flag)
    func key(_ r: CmpRef) -> Int {
        let k: Int
        switch r.kind {
        case .none: k = 0; case .aCirc: k = 1; case .sCirc: k = 2; case .vCirc: k = 3; case .cCirc: k = 4
        case .iPrt: k = 5; case .oPrt: k = 6; case .assgnBlk: k = 7
        }
        return k << 40 | r.index
    }
    var pos: [Int: Int] = [:]
    for (i, r) in circ.cmpRefs.enumerated() where pos[key(r)] == nil { pos[key(r)] = i }
    var npred = [Int](repeating: 0, count: circ.cmpRefs.count)
    circ.succRefs = [:]
    // assign blocks as readers: setNodeRefs rebuilds nodeSinks from gates, registers and children only, which
    // drops the assign blocks CircDef registered there, so their reads are taken from assgnBlkReads
    var assignReaders: [Int: [Int]] = [:]   // node -> positions of the assign blocks reading it
    for (k, reads) in circ.assgnBlkReads.enumerated() {
        guard let p = pos[key(CmpRef(kind: .assgnBlk, index: k))] else { continue }
        for n in Set(reads) { assignReaders[n, default: []].append(p) }
    }
    for (wi, w) in circ.cmpRefs.enumerated() where pos[key(w)] == wi {
        var succ = Set<Int>()
        for n in orderingWrites(circ, w) {
            for r in circ.nodes[n].nodeSinks { if let p = pos[key(r)], p != wi { succ.insert(p) } }
            for p in assignReaders[n] ?? [] where p != wi { succ.insert(p) }
        }
        let list = succ.sorted()                                    // declaration order, deterministic
        circ.succRefs[w] = list.map { circ.cmpRefs[$0] }
        for p in list { npred[p] += 1 }
    }
    for (i, ref) in circ.cmpRefs.enumerated() { circ.refCnts[ref] = npred[i] }

    for ref in circ.cmpRefs {
        if circ.refCnts[ref] == 0 {
            circ.sortArry.append(ref)
        }
    }

    // Check for duplicates in cmpRefs or sortArry before sorting
    let cmpRefDups = Dictionary(circ.cmpRefs.map { ($0, 1) }, uniquingKeysWith: +).filter { $0.value > 1 }
    let sortArryDups = Dictionary(circ.sortArry.map { ($0, 1) }, uniquingKeysWith: +).filter { $0.value > 1 }

    sortCmpRefs(circ)
    if circ.evalOrder.count != circ.cmpRefs.count {
        // A loop among the children that no register breaks (drivesOrdering).
        // PortDeps has reported it if it is a combinational loop. Order the
        // rest as declared and let eval() repeat the async pass until it
        // settles (designer, 2026-10-29: warn, and keep the repeats for it).
        let missing = circ.cmpRefs.filter { !circ.evalOrder.contains($0) }
        let names = missing.compactMap { ref -> String? in
            guard ref.kind == .vCirc || ref.kind == .cCirc else { return nil }
            return circ.cCircs[ref.index].name
        }
        dbg("= \(circ.module): loop among \(names.joined(separator: ", ")) -- async pass repeats until stable")
        if !PortDeps.warned.contains("order:" + circ.module) {
            PortDeps.warned.insert("order:" + circ.module)
            print("WARNING: \(circ.module): evaluation order has a loop among \(names.joined(separator: ", ")); the async pass repeats until stable")
        }
        circ.evalOrder += missing
        circ.hasLoop = true
    }
    EvalOrderDump.record(circ)
}

public func getIndxs(_ circ: Circuit) -> [Int] {
    var indxs: [Int] = [circ.index]

    var crc = circ.parent
    var lastCrc: Circuit? = crc ?? nil

    while let cur = crc {
        indxs.append(cur.index)
        lastCrc = cur
        crc = cur.parent
    }

    indxs.reverse()
    circ.head = lastCrc
    return indxs
}

public func setNodeRefs(_ circ: Circuit) {
    for i in circ.nodes.indices {
        circ.nodes[i].nodeDrvr = CmpRef(kind: .none, index: 0)
        circ.nodes[i].nodeSinks = []
    }

    for (aindx, acirc) in circ.aCircs.enumerated() {
        let cmpRef = CmpRef(kind: .aCirc, index: aindx)
        let noneRef = CmpRef(kind: .none, index: 0)
        if !circ.cmpRefs.contains(cmpRef) {
            if circ.cmpRefs.contains(noneRef) {
                circ.cmpRefs = [cmpRef]
            } else {
                circ.cmpRefs.append(cmpRef)
            }
        }
        for idx in acirc.inps {
            if !circ.nodes[idx].nodeSinks.contains(cmpRef) {
                circ.nodes[idx].nodeSinks.append(CmpRef(kind: .aCirc, index: aindx))
            }
        }

        for idx in acirc.outs{
            if circ.nodes[idx].nodeDrvr.kind == .none {
                circ.nodes[idx].nodeDrvr = (CmpRef(kind: .aCirc, index: aindx))
            }
        }
    }

    for (sindx, scirc) in circ.sCircs.enumerated() {
        let cmpRef = CmpRef(kind: .sCirc, index: sindx, sync: true)
        if !circ.cmpRefs.contains(cmpRef) {
            circ.cmpRefs.append(cmpRef)
        }
        for idx in scirc.inps {
            if !circ.nodes[idx].nodeSinks.contains(cmpRef) {
                circ.nodes[idx].nodeSinks.append(CmpRef(kind: .sCirc, index: sindx, sync: true))
            }
        }

        for idx in scirc.outs{
            if circ.nodes[idx].nodeDrvr.kind == .none {
                circ.nodes[idx].nodeDrvr = (CmpRef(kind: .sCirc, index: sindx, sync: true))
            }
        }
    }

    for (vindx, vcirc) in circ.vCircs.enumerated() {
        let cmpRef = CmpRef(kind: .vCirc, index: vindx, sync: true)
        if !circ.cmpRefs.contains(cmpRef) {
            circ.cmpRefs.append(cmpRef)
        }
        for prt in vcirc.iPrts{
            let nd = prt.node
            if nd == "VDD" || nd == "VSS" {
                continue
            } else {
                let idx = circ.nodeLU[nd]!
                if !circ.nodes[idx].nodeSinks.contains(cmpRef) {
                    circ.nodes[idx].nodeSinks.append(CmpRef(kind: .vCirc, index: vindx, sync: true))
                }
            }
        }

        for prt in vcirc.oPrts{
            let nd = prt.node
            let idx = circ.nodeLU[nd]!
            if circ.nodes[idx].nodeDrvr.kind == .none {
                circ.nodes[idx].nodeDrvr = (CmpRef(kind: .vCirc, index: vindx))
            }
        }
    }

    for (cindx, ccirc) in circ.cCircs.enumerated() {
        let ref: CmpRef
        let sync = circ.cCircs[cindx].sync
        if ccirc.kind == "verilog" {
            ref = CmpRef(kind: .vCirc, index: cindx, sync: sync)
        } else {
            ref = CmpRef(kind: .cCirc, index: cindx, sync: sync)
        }

        let cmpRef = ref
        if !circ.cmpRefs.contains(cmpRef) {
            circ.cmpRefs.append(cmpRef)
        }
        for prt in ccirc.iPrts{
            let nd = prt.node
            if nd == "VDD" || nd == "VSS" {
                continue
            }
            guard let idx = circ.nodeLU[baseName(nd)] else { continue }
            if !circ.nodes[idx].nodeSinks.contains(cmpRef) {
                circ.nodes[idx].nodeSinks.append(cmpRef)
            }
        }

        // Set the nodeDrvr for the parent node
        for prt in ccirc.oPrts{
            let nd = prt.node
            if nd == "VDD" || nd == "VSS" {
                continue
            } else {
                guard let idx = circ.nodeLU[nd] else {
                    preconditionFailure(
                        "Child '\(ccirc.module)' output port '\(prt.port)' is wired to parent node '\(nd)', " +
                        "but that node is not in parent '\(circ.module)' nodeLU"
                    )
                }
                if circ.nodes[idx].nodeDrvr.kind == .none {
                    if ccirc.kind == "verilog" {
                        circ.nodes[idx].nodeDrvr = (CmpRef(kind: .vCirc, index: cindx))
                    } else {
                        circ.nodes[idx].nodeDrvr = (CmpRef(kind: .cCirc, index: cindx))
                    }
                }
            }
        }
    }

    circ.evalOrder.removeAll(keepingCapacity: true)
}

/// Records node indx's change: its current value at its updTm, or (value, tm)
/// when given (a bit written for an earlier time, Circuit.mergeBits).
public func saveChng(_ circ: Circuit, indx: Int, value: Int? = nil, tm: Int? = nil) {
    var saved = circ.savedNodes?.contains(indx) ?? true
    if saved && Glbls.chngsStopTm >= 0 && (tm ?? circ.nodes[indx].updTm) > Glbls.chngsStopTm {
        saved = circ.keptNodes.contains(indx) && SaveList.keepAfterStop(tm ?? circ.nodes[indx].updTm)
    }
    if !saved && !Glbls.debugOn {               // only counted (the debug log below names every change)
        circ.capacTrns += circ.nodes[indx].capac
        Glbls.chngCount &+= 1
        return
    }
    var ndStr: String = ""
    let indxs = getIndxs(circ)
    let nd = circ.nodes[indx]
    let val = value ?? nd.node.value
    let updTm = tm ?? nd.updTm
    let ndChng = NodeChng(circIndxs: indxs, nodeIndx: indx, value: val,
        updTm: updTm, nbits: nd.node.nbits, capac: nd.capac)
    if !(nd.name == "CLK_") {
        ndStr = makeNm(circ, nodeIndx: indx)
        // print("Time: \(nd.updTm), node: \(ndStr), value: \(nd.node.value)")
        dbg("= Time: \(updTm), node: \(ndStr), value: \(val)")
    }
    circ.capacTrns += nd.capac

    Glbls.chngCount &+= 1
    if !saved { return }
    // The saving limit (Glbls.maxSavedChngs): once reached, save to the end of that period (k*per, (k+1)*per]
    // and no later (`saved` above), so the saved changes are whole periods.
    if Glbls.chngsStopTm < 0 && Glbls.maxSavedChngs > 0 && Glbls.nodeChngs.count >= Glbls.maxSavedChngs {
        let per = Glbls.period
        Glbls.chngsStopTm = per > 0 ? ((updTm + per - 1) / per) * per : updTm
    }
    Glbls.nodeChngs.append(ndChng)
    Glbls.allChngs.append((ndStr, (updTm, val)))
}

// Per-always-block runtime state, per Circuit instance
public struct AlwaysState {
    public var chngWtchs: [SensWatch]?          // nodes edges/changes that trigger eval
    public var noblk: [ScheduledUpdate] = []  // pending non-blocking updates
    public var stack: [Value] = []              // this always-block's private VM stack
    public var blk: [ScheduledUpdate] = []
    public var updTm: Int = -1
    public var trigTm: Int = 0                  // time of the change that last triggered it
}

// Per-init-block runtime state, per Circuit instance
public struct InitState {
    public var noblk: [ScheduledUpdate] = []
    public var stack: [Value] = []
    public var blk: [ScheduledUpdate] = []
    public var updTm: Int = -1
}

public struct AssgnState {
    public var stack: [Value] = []
    public var blk: [ScheduledUpdate] = []
    public var updTm: Int = -1
}

public func genCirc(_ circ_nm: String) -> Circuit? {
    var circDef = Glbls.circDef(for: circ_nm)
    if circDef == nil {
        circDef = makeCircDef(circ_nm)
        if circDef == nil { return nil }
    }
    assert(Glbls.circDef(for: circ_nm) != nil, "Error: making CircDef for \(circ_nm) failed")
    let circ = circDef!.toCircuit()
    return circ
}

public final class Circuit {

    nonisolated(unsafe)
    private static var circuitCache: [String: Circuit] = [:]

    public var module: String = ""
    public var kind: String = ""
    public var name: String = ""
    public var params: [Param] = []
    public var iPrts: [PortDef] = []
    public var oPrts: [PortDef] = []
    public var nodes: [Nod] = []
    public var iNods: [Int] = []
    public var alwaysStates: [AlwaysState] = []   // one per AlwaysBlckAST in CircDef
    public var initStates: [InitState] = []       // one per InitBlckAST in CircDef
    public var assgnStates: [AssgnState] = []   // one per AssgnBlckAST

    /// Verilog `integer` variables -- and any other non-node variable a block
    /// assigns -- kept per instance across eval() calls. Blocks see them as
    /// Context.vars; eval() hands them in and stores them back, so e.g. a
    /// flip-flop's `initial chngs = 0;` is still there when its always block
    /// runs `chngs = chngs + 1`. They are not nodes, so nodes/nodeLU and every
    /// node index (Map/Chngs, capacitances.yml) are unaffected.
    public var vars: [String: Value] = [:]
    var varsSeeded: Bool = false

    var instanceCircDef: CircDef? = nil  // instance-specific CircDef (may have overridden params)
    var aCircs: [Gate] = []
    var sCircs: [Reg] = []
    var vCircs: [Circuit] = []
    var cCircs: [Circuit] = []
    // Per-continuous-assign write/read node indices, index i corresponding to
    // circDef.assgnBlcks[i] (i is "the Nth .assgnblck encountered in
    // self.behav" — see CircDef.md). Populated by CircDef.toCircuit() so
    // .assgnBlk CmpRefs can be scheduled via Kahn's algorithm like any other
    // component, instead of running unconditionally every timestep.
    var assgnBlkWrites: [[Int]] = []
    var assgnBlkReads: [[Int]] = []
    weak var parent: Circuit? = nil
    weak var head: Circuit? = nil
    var cmpRefs: [CmpRef] = []
    var evalOrder: [CmpRef] = []
    /// evalOrder couldn't be completed (a loop among children that no
    /// register breaks; see drivesOrdering and PortDeps): the async pass is
    /// repeated until nothing changes.
    var hasLoop: Bool = false
    /// The nodes whose changes are saved; nil: all of them (SaveList).
    var savedNodes: Set<Int>? = nil
    /// Nodes that go on being saved after the saving limit (SaveList: the top circuit's and the listed nodes).
    var keptNodes: Set<Int> = []
    /// Latest updTm of any node read by the assign block now running (reset
    /// by runAssignBlck, raised by Context.readNode). An assign's output
    /// arrives at that time plus its delays, as a gate's does -- so e.g.
    /// `assign QP = STATE` follows STATE's clock-edge time, not the sweep time.
    var asgnReadTm: Int = Int.min
    /// Whether a node changed at asgnReadTm was launched by a register (Nod.launched).
    var asgnReadLaunched: Bool = false
    var loopCapWarned: Bool = false
    static let loopIterCap = 16
    var sortArry: [CmpRef] = []
    var refCnts: [CmpRef: Int] = [:]
    var succRefs: [CmpRef: [CmpRef]] = [:]   // ordering edges: writer -> readers (initializeCmpCnts)
    public var nodeLU: [String: Int] = ["VSS": 1000000, "VDD": 1000001]
    /// Every always block's watch on each node: a node in several blocks'
    /// sensitivity lists (DG_DER_3X2's CLK: `@(CLK or ENBL)` and
    /// `@(negedge CLK or posedge R)`) must wake each of them. One watch per
    /// node woke only the first block, so the flip-flop's never ran.
    var snstvLU: [Int: [SensWatch]] = [:]
    var alwysNoSns: [Int] = []
    var alwysStk: [Int] = []
    var parms: [Parm] = []
    var sens: Sens? = nil // to have simulation of circuit once per clock edge
    var delay: Delay = Delay(fixed: 25, outcap: 10)
    var initialized: Bool = false
    var index: Int = -1
    var indexs: [Int] = []
    var sync: Bool = false
    var capacTrns: Int = 0
    var powerScale: Int = 1024

    public init(circ: Circuit) {
        self.module = circ.module
        self.kind = circ.kind
        self.name = circ.name
        self.nodes = circ.nodes
        self.nodeLU = circ.nodeLU
        self.iPrts = circ.iPrts
        self.oPrts = circ.oPrts
        self.cmpRefs = circ.cmpRefs
        self.aCircs = circ.aCircs
        self.sCircs = circ.sCircs
        self.vCircs = circ.vCircs
        self.cCircs = circ.cCircs
        self.evalOrder = circ.evalOrder
        self.parms = circ.parms
        self.sens = circ.sens
        self.initialized = circ.initialized
    }

    public init(nodes: [Nod], nodeLU: [String:Int], cmpRefs: [CmpRef], evalOrder: [CmpRef]) {
        self.nodes = nodes
        self.nodeLU = nodeLU
        self.cmpRefs = cmpRefs
        self.evalOrder = evalOrder
    }

    // Phase 1: build a minimal circuit from YAML
    static func fromYAML(_ circ_nm: String) -> (Circuit, [String: ArryVal])? {
        guard let ymlStr = try? getCircYmlStr(named: circ_nm),
              let circDct = yamlLoad(ymlStr),
              let nodesVal = circDct["nodes"],
              case let .nodes(nodesArray) = nodesVal
        else { return nil }

        guard let kind = yamlKind(from: ymlStr) else {
            print("Could not determine YAML kind")
            return nil
        }

        if !(kind == "subcircuit" || kind == "subcirc") {
            print("makeCircDef should only called for kind=subcirc and not kind = \(kind)")
            return nil
        }

        var nodeLU: [String: Int] = [:]
        var nodes: [Nod] = []

        for (i, node) in nodesArray.enumerated() {
            switch node {
            case .name(let s):
                nodeLU[s] = i
                nodes.append(Nod(s))
            case .def(let def):
                nodeLU[def.name] = i
                nodes.append(Nod(def.name))
            }
        }

        let circuit = Circuit(nodes: nodes, nodeLU: nodeLU, cmpRefs: [], evalOrder: [])

        guard case let .str(mdl) = circDct["module"] else {
            preconditionFailure("Circuit module must be present")
        }
        circuit.module = mdl

        guard case let .str(typ) = circDct["kind"] else {
            preconditionFailure("Circuit kind must be present")
        }
        circuit.kind = typ

        return (circuit, circDct)
    }

    // Phase 2: mutate the circuit in place
    public func wireFromDict(_ circ_nm: String, circDct: [String: ArryVal]) {
        MakeCircuit(circ_nm, circDct: circDct, circuit: self)
    }

    // Optional factory that does both phases
    public static func make(_ circ_nm: String) -> Circuit? {
        guard let (circuit, circDct) = fromYAML(circ_nm) else { return nil }
        circuit.wireFromDict(circ_nm, circDct: circDct)
        setNodeRefs(circuit)
        if circuit.evalOrder == [] {
            initializeCmpCnts(circuit)
        }

        guard case let .str(typ) = circDct["kind"] else {
            preconditionFailure("Circuit kind must be present")
        }
        circuit.kind = typ

        if circuit.evalOrder.isEmpty && !circuit.cmpRefs.isEmpty {
            preconditionFailure("Circuit '\(circuit.module)' has empty evalOrder but non-empty cmpRefs — evaluation order could not be determined")
        }
        // Circuits with no components (e.g. passive stubs) may legitimately have an empty evalOrder.

        if circuit.parms.contains(Parm(name: "circuit", value: .str("sync"))) {
            circuit.sync = true
        }

        return circuit
    }

    public init(iPrts: [PortDef], oPrts: [PortDef], nodes: [Nod], nodeLU: [String:Int]) {
        self.iPrts = iPrts
        self.oPrts = oPrts
        self.nodes = nodes
        self.nodeLU = nodeLU
    }

    // Main init from yaml file stored in library
    public convenience init?(_ circ_nm: String) {
        // 1) parse YAML → some intermediate representation
        //    (using Yams, etc.)

        guard let ymlStr = try? getCircYmlStr(named: circ_nm) else {
            print("Error: failed to get contents of Yaml file")
            return nil
        }

        guard let circDct = yamlLoad(ymlStr) else {
            print("Failed to load YAML for circuit \(circ_nm), ymlStr: \(ymlStr)")
            return nil
        }

        guard let nodesVal = circDct["nodes"] else {
            print("no nodes entry")
            return nil
        }

        guard case let .nodes(nodesArray) = nodesVal else {
            print("nodes entry is not .nodes")
            return nil
        }

        var nodeLU: [String:Int] = [:]
        var Nodes: [Nod] = []

        for (i, node) in nodesArray.enumerated() {
            switch node {
            case .name(let s):
                // print("plain name: \(s)")
                nodeLU[s] = i
                Nodes.append(Nod(s))

            case .def(let def):
                // print("def name: \(def.name), nbits: \(def.nbits)")
                nodeLU[def.name] = i
                Nodes.append(Nod(def.name))
            }
        }

        let (circuit, cDct) = Circuit.fromYAML(circ_nm)!

        self.init(nodes: circuit.nodes, nodeLU: circuit.nodeLU, cmpRefs: [], evalOrder: [])
        self.module = circuit.module
        self.kind = circuit.kind

        // MakeCircuit is the main function (in CircuitIO) to construct a Circuit from a YamlDct
        MakeCircuit(circ_nm, circDct: cDct, circuit: self)
    }

    // Initializing a circuit using Circuit(named: "Module") first trys to retrieve the Circuit from a cache
    // When the Circuit has already been cached, Yaml lookup is not necessary, sorting evalOrder is not necessary
    public convenience init?(module: String, name: String) {
        if let cached = Circuit.circuitCache[module] {
            self.init(circ: cached)
            self.name = name
            return
        }

        // Build a new Circuit from YAML
        guard let circuit = Circuit.make(module) else {
            return nil
        }
        circuit.name = name

        if circuit.evalOrder == [] {
            initializeCmpCnts(circuit) // already done since we changed to .make(module)
        }

        // Cache the instance
        Circuit.circuitCache[module] = circuit

        // Initialize self as an alias of the cached instance
        /*
        self.init(nodes: circuit.nodes, nodeLU: circuit.nodeLU,
            cmpRefs: circuit.cmpRefs, evalOrder: circuit.evalOrder)
            */
        self.init(circ: circuit)
    }

    func attachBehavior(from circDef: CircDef) {
        let alwaysCount = circDef.alwaysBlcks.count
        self.alwaysStates = Array(
            repeating: AlwaysState(),
            count: alwaysCount
        )

        let initCount = circDef.initBlcks.count
        self.initStates = Array(
            repeating: InitState(),
            count: initCount
        )

        let assgnCount = circDef.assgnBlcks.count
        self.assgnStates = Array(
            repeating: AssgnState(),
            count: assgnCount
        )
    }

    /// Queue always block idx, remembering when its trigger changed: a
    /// clocked block runs at that time (runAlwysBlck), not at the sweep time.
    func trigger(_ idx: Int, tm: Int) {
        alwysStk.append(idx)
        if alwaysStates.indices.contains(idx) { alwaysStates[idx].trigTm = tm }
    }

    /// A node changed to newVal: trigger every always block watching it
    /// whose edge condition holds, then record the new value in each watch.
    func fireWatches(_ ndIndx: Int, newVal: Int, tm: Int) {
        guard let wtchs = self.snstvLU[ndIndx] else { return }
        for (k, wtch) in wtchs.enumerated() {
            let fire: Bool
            switch wtch.edge {
            case .posedge: fire = wtch.value == 0 && newVal == 1
            case .negedge: fire = wtch.value == 1 && newVal == 0
            case .all, .level: fire = (wtch.value ^ newVal) != 0
            }
            if fire {
                self.trigger(wtch.alwysIndx, tm: tm)
            }
            self.snstvLU[ndIndx]![k].value = newVal
        }
    }

    /// supersede: a combinational write (an assign, or a blocking assignment
    /// in an always block without a clock edge). One stamped earlier than the
    /// node's latest change replaces it: that change was computed before
    /// this earlier input change had arrived (cells are evaluated in
    /// dependency order, not time order). TST_CNTRM8's DG_TDER_6X2: L0_IN =
    /// 1 at 70 ps (T rose, L read as 0) was recorded before L0_IN = 0 at 65
    /// ps (L rose at 65), and the dump read 1 from 70 on (2026-10-28).
    func setNode(_ ndNm: String, val: Int, tm: Int, supersede: Bool = false, launched: Bool = false) {
        guard let ndIndx = self.nodeLU[ndNm] else {
            print("⚠️ setNode: node '\(ndNm)' not found in circuit '\(self.module)' — skipping")
            return
        }
        if supersede && tm < self.nodes[ndIndx].updTm {
            self.mergeBits(ndIndx, mask: -1, bits: val, tm: tm, overwriteLater: true, launched: launched)
            return
        }
        if self.nodes[ndIndx].node.value != val {
            self.nodes[ndIndx].commit(val, tm: tm, launched: launched)
            self.fireWatches(ndIndx, newVal: val, tm: tm)
            saveChng(self, indx: ndIndx)
        }
    }

    // Merge a single bit into a multi-bit node without disturbing other bits.
    // Used when a gate drives only one bit of a wider bus (e.g. b1_15 → QD_[15]).
    func setNodeBit(_ ndNm: String, bitIndex: Int, bitVal: Int, tm: Int, launched: Bool = false) {
        guard let ndIndx = self.nodeLU[ndNm] else {
            preconditionFailure("Node not found: '\(ndNm)' in circuit '\(self.module)'")
        }
        self.mergeBits(ndIndx, mask: 1 << bitIndex, bits: (bitVal & 1) << bitIndex, tm: tm, launched: launched)
    }

    // Merges `val` into bits [msb:lsb] of node `ndNm`, preserving the node's other
    // bits — the multi-bit-slice counterpart of setNodeBit(_:bitIndex:bitVal:tm:),
    // used when an output port drives a range (e.g. "S[3:2]") of a wider parent node.
    func setNodeBits(_ ndNm: String, msb: Int, lsb: Int, val: Int, tm: Int, launched: Bool = false) {
        guard let ndIndx = self.nodeLU[ndNm] else {
            preconditionFailure("Node not found: '\(ndNm)' in circuit '\(self.module)'")
        }
        let width = msb - lsb + 1
        let mask = ((1 << width) - 1) << lsb
        self.mergeBits(ndIndx, mask: mask, bits: (val << lsb) & mask, tm: tm, launched: launched)
    }

    // Sets the `mask` bits of node ndIndx to `bits` from time tm on. Children
    // write their bits of a bus in evaluation order, not time order: in
    // TST_CLA4, CLA2_1's bit 0 (due at 10532 ps) was written before bit 1 (due
    // at 10504), and merging bit 1 into the latest value recorded S = 2 at
    // 10504 where it was 3 (and 0 at 10532 where it was 2). A write earlier
    // than the node's latest change is merged into the value at its own time,
    // and into every later value and recorded change of the node.
    /// overwriteLater (setNode's supersede): rewrite the later values and
    /// records even when the value at tm doesn't change -- they were
    /// computed before this write's input had arrived.
    func mergeBits(_ ndIndx: Int, mask: Int, bits: Int, tm: Int, overwriteLater: Bool = false,
                   launched: Bool = false) {
        let merge = { (v: Int) in (v & ~mask) | bits }
        let nd = self.nodes[ndIndx]
        if tm >= nd.updTm {
            let oldVal = nd.node.value
            let newVal = merge(oldVal)
            if oldVal != newVal {
                self.nodes[ndIndx].commit(newVal, tm: tm, launched: launched)
                self.fireWatches(ndIndx, newVal: newVal, tm: tm)
                saveChng(self, indx: ndIndx)
            }
            return
        }
        let oldAt = nd.value(at: tm)
        let newAt = merge(oldAt)
        if oldAt == newAt && !overwriteLater { return }
        // The later values: the history after tm, and the current value.
        for i in self.nodes[ndIndx].hist.indices where self.nodes[ndIndx].hist[i].tm > tm {
            self.nodes[ndIndx].hist[i].value = merge(self.nodes[ndIndx].hist[i].value)
        }
        let oldCur = nd.node.value
        self.nodes[ndIndx].node.value = merge(oldCur)
        // The value from tm until the next later change.
        var hist = self.nodes[ndIndx].hist
        let at = hist.firstIndex(where: { $0.tm > tm }) ?? hist.count
        hist.insert((tm: tm, value: newAt, launched: launched), at: at)
        if hist.count > Nod.histDepth { hist.removeFirst(hist.count - Nod.histDepth) }
        self.nodes[ndIndx].hist = hist
        // The later recorded changes (recent: a gate delay or so ahead).
        let indxs = getIndxs(self)
        var i = Glbls.nodeChngs.count - 1
        var looked = 0
        while i >= 0 && looked < 4096 {
            let c = Glbls.nodeChngs[i]
            if c.nodeIndx == ndIndx && c.updTm > tm && c.circIndxs == indxs {
                Glbls.nodeChngs[i] = NodeChng(circIndxs: c.circIndxs, nodeIndx: c.nodeIndx,
                                              value: merge(c.value), updTm: c.updTm,
                                              nbits: c.nbits, capac: c.capac)
                if i < Glbls.allChngs.count && Glbls.allChngs[i].1.0 == c.updTm {
                    Glbls.allChngs[i].1.1 = merge(Glbls.allChngs[i].1.1)
                }
            }
            i -= 1
            looked += 1
        }
        if oldAt != newAt {
            saveChng(self, indx: ndIndx, value: newAt, tm: tm)
        }
        if self.nodes[ndIndx].node.value != oldCur {
            self.fireWatches(ndIndx, newVal: self.nodes[ndIndx].node.value, tm: tm)
        }
    }

    /// self.vars, after seeding each scalar `integer` declared in cDef to 0
    /// on first use (Verilog starts it at x; this simulator is two-state).
    func persistentVars(_ cDef: CircDef) -> [String: Value] {
        if !varsSeeded {
            for group in cDef.decls {
                for d in group where d.kind == "Integer" && (d.length ?? []).isEmpty && vars[d.name] == nil {
                    vars[d.name] = .int(0)
                }
            }
            varsSeeded = true
        }
        return vars
    }

    func eval(async: Bool, tm: Int) {
        // first set all input nodes, and then evaluate Cmps in order
        // set previously at init
        // print("In cCirc evaluation of: \(self.name) at time \(tm)")

        dbg("= \(self.module), name: \(self.name), tm: \(tm)")

        var ctx: Context!
        if self.kind == "verilog" {
            let circDefForCtx = self.instanceCircDef ?? Glbls.circDef(for: self.module)!
            ctx = Context(circDef: circDefForCtx, vars: persistentVars(circDefForCtx))
        }
        // Keep this evaluation's variables for the next one, on every exit path.
        defer { if ctx != nil { self.vars = ctx.vars } }

        if self.parent != nil {
            for prt in self.iPrts {
                if prt.node == "VDD" {
                    self.setNode(prt.port, val: 1, tm: tm)
                    continue
                }
                if prt.node == "VSS" {
                    self.setNode(prt.port, val: 0, tm: tm)
                    continue
                }
                let extlNd = self.parent!.nodes[prt.extlIndx]
                // If the port connection is a bit-slice (e.g. "FRQ[33:16]"), extract those bits.
                let portVal: Int
                if let bracketRange = prt.node.range(of: "[") {
                    let spec = String(prt.node[bracketRange.upperBound...].dropLast()) // "33:16" or "3"
                    if let colon = spec.firstIndex(of: ":") {
                        let msb = Int(spec[..<colon]) ?? 0
                        let lsb = Int(spec[spec.index(after: colon)...]) ?? 0
                        portVal = extlNd.node.selBits(n1: msb, n2: lsb).value
                    } else {
                        let bit = Int(spec) ?? 0
                        portVal = extlNd.node.selBits(n1: bit, n2: bit).value
                    }
                } else {
                    portVal = extlNd.node.value
                }
                self.setNode(prt.port, val: portVal, tm: extlNd.updTm, launched: extlNd.launched)
            }
        }

        if self.kind == "verilog" && self.initialized == false {
            for (i, circ) in cCircs.enumerated() {
                let cDef = circ.instanceCircDef ?? Glbls.circDef(for: cCircs[i].module)!
                var vctx = Context(circDef: cDef, vars: circ.persistentVars(cDef))
                vctx.circ = cCircs[i]
                // attachBehavior (inside simVrlgInits) must run before setChngWtchs
                // so that alwaysStates is populated when watchers are registered.
                circ.simVrlgInits(ctx: &vctx)
                circ.vars = vctx.vars   // e.g. `initial chngs = 0;` -- keep it for eval()
                circ.setChngWtchs(cDef)
            }
            self.simVrlgInits(ctx: &ctx)
            self.setChngWtchs(ctx.circDef)
            self.initialized = true
        }

        // Latest input-arrival time: used in both the initial assign run and the
        // post-always-block re-run so that accumulated upstream delays propagate
        // through the full combinational chain (e.g. CMPL after ADDR, H/F after MLT1).
        let inputTm = (self.kind == "verilog" && !self.sync)
            ? self.iPrts.reduce(tm) { max($0, self.nodes[$1.intlIndx].updTm) }
            : tm

        // Continuous assigns (kind .assgnBlk) are dispatched below, via
        // evalOrder in Kahn's-algorithm order, alongside gates/instances —
        // not run unconditionally here. See CircDef.md.

        if async == true {
          var iter = 0
          repeat {
            let chngsBefore = Glbls.chngCount
            iter += 1
            for cmp in evalOrder {
                switch cmp.kind {
                case .aCirc:
                    // print("In: \(self.name), evaluating aCirc[\(cmp.index)]")
                    dbg("In: \(self.name), evaluating aCirc[\(cmp.index)]")
                    aCircs[cmp.index].eval(tm: tm)
                case .sCirc:
                    // print("In: \(self.name), evaluating sCirc[\(cmp.index)]")
                    sCircs[cmp.index].eval(tm: tm)
                case .vCirc:
                    dbg("In: \(self.name), evaluating vCirc[\(cmp.index)]")
                    let circ = cCircs[cmp.index]
                    ctx.circ = circ
                    circ.eval(async: true, tm: tm)
                    continue
                case .cCirc:
                    // print("In: \(self.name), evaluating cCirc[\(cmp.index)] with name: \(cCircs[cmp.index].name)")
                    dbg("In: \(self.name), evaluating cCirc[\(cmp.index)] with name: \(cCircs[cmp.index].name)")
                    cCircs[cmp.index].eval(async: true, tm: tm)
                case .assgnBlk:
                    dbg("In: \(self.name), evaluating assgnBlk[\(cmp.index)]")
                    ctx.circ = self
                    ctx.simTime = inputTm
                    self.runAssignBlck(cmp.index, ctx: &ctx)
                default:
                    // print("not .aCirc or .cCirc, skipping")
                    break
                }
            }
            if !hasLoop || Glbls.chngCount == chngsBefore { break }
            if iter >= Circuit.loopIterCap {
                if !loopCapWarned {
                    print("WARNING: \(self.module) \(self.name): async pass still changing after "
                          + "\(Circuit.loopIterCap) repeats at t=\(tm) -- combinational loop?")
                    loopCapWarned = true
                }
                break
            }
          } while true
        } else {
            for cmp in evalOrder {
                switch cmp.kind {
                case .aCirc:
                    // print("In: \(self.name), not evaluating aCirc[\(cmp.index)]")
                    dbg("In: \(self.name), not evaluating aCirc[\(cmp.index)]")
                    // aCircs[cmp.index].eval(tm: tm)
                case .sCirc:
                    // print("In: \(self.name), evaluating sCirc[\(cmp.index)]")
                    sCircs[cmp.index].eval(tm: tm)
                case .vCirc:
                    // print("In: \(self.name), evaluating vCirc[\(cmp.index)]")
                    dbg("In: \(self.name), evaluating vCirc[\(cmp.index)]")
                    let circ = cCircs[cmp.index]
                    // At the start-up launch a composite launches too (its
                    // registers drive their outputs, then its gates follow),
                    // rather than running its registers' every assign from
                    // inputs not yet final.
                    if circ.sync || (PortDeps.launching && !circ.cCircs.isEmpty) {
                        circ.eval(async: false, tm: tm)
                    } else {
                        circ.eval(async: true, tm: tm)
                    }
                    // circ.simVrlgAlwys(ctx: &ctx)
                    // vCircs[cmp.index].eval(async: false, tm: tm)
                case .cCirc:
                    // print("In: \(self.name), evaluating cCirc[\(cmp.index)] with name: \(cCircs[cmp.index].name)")
                    dbg("In: \(self.name), evaluating cCirc[\(cmp.index)] with name: \(cCircs[cmp.index].name)")
                    cCircs[cmp.index].eval(async: false, tm: tm)
                case .assgnBlk:
                    // Continuous assigns are combinational/async-only,
                    // like .aCirc — not re-evaluated on the sync pass.
                    // Except at the start-up launch: a register's output
                    // assigns (QP = STATE, QN = ~STATE) drive its initial
                    // value out before anything reads it (PortDeps.launching).
                    if PortDeps.launching && PortDeps.of(self).launchAssigns.contains(cmp.index) {
                        ctx.circ = self
                        ctx.simTime = inputTm
                        self.runAssignBlck(cmp.index, ctx: &ctx)
                    } else {
                        dbg("In: \(self.name), not evaluating assgnBlk[\(cmp.index)] (async only)")
                    }
                default:
                    // print("not .sCirc or .vCirc or .cCirc, skipping")
                    break
                }
            }
            // Start-up launch in a composite: its registers have now driven
            // their outputs, so carry them through its combinational children
            // in order (CNTRE4: QN -> NAND3 -> NOR5 -> NAND4 -> INV_0 -> COUT),
            // as they come before the registers in evalOrder. Then the parent's
            // propagation pass reads final register-driven outputs (Part C).
            if PortDeps.launching && !cCircs.isEmpty {
                for cmp in evalOrder {
                    switch cmp.kind {
                    case .aCirc:
                        aCircs[cmp.index].eval(tm: tm)
                    case .vCirc, .cCirc:
                        // Combinational children again, now after the
                        // registers; a composite child relaunches itself.
                        let child = cCircs[cmp.index]
                        if child.sync { break }
                        child.eval(async: !child.cCircs.isEmpty ? false : true, tm: tm)
                    case .assgnBlk:
                        ctx.circ = self
                        ctx.simTime = inputTm
                        self.runAssignBlck(cmp.index, ctx: &ctx)
                    default:
                        break
                    }
                }
            }
        }

        // Not during the start-up launch: there registers only drive their
        // initial values (launchAssigns). An always block woken by that runs in
        // the propagation pass that follows, with final inputs (TST_JKES_4X2:
        // ENBL would otherwise be computed from a next state not yet derived
        // from the inputs, 1 then 0 at 0 ps).
        if self.kind == "verilog" && !self.alwaysStates.isEmpty && !PortDeps.launching {
            for indx in self.alwysNoSns {
                self.alwysStk.append(indx)
            }
            // An always block's result read by a continuous assign (a
            // latch's `assign QP = STR`, STR <= #d D) must reach the assign
            // now, stamped with the reg's own time (asgnReadTm), not at the
            // cell's next input event: TST_LTCHR_4X1's QP followed STR only
            // at the next CP edge, half a period late (2026-10-28). So re-run
            // the assigns after the always blocks while either changes
            // something; an assign change can wake an always block again.
            var iter = 0
            while !self.alwysStk.isEmpty && iter < Circuit.loopIterCap {
                iter += 1
                ctx.circ = self
                ctx.simTime = inputTm
                let chngsBefore = Glbls.chngCount
                self.simVrlgAlwys(ctx: &ctx)
                self.alwysStk = []
                if Glbls.chngCount == chngsBefore { break }
                for cmp in evalOrder where cmp.kind == .assgnBlk {
                    ctx.circ = self
                    ctx.simTime = inputTm
                    self.runAssignBlck(cmp.index, ctx: &ctx)
                }
            }
        }

        for cmp in evalOrder {
            switch cmp.kind {
            case .aCirc:
                dbg("In: \(self.name), evaluating aCirc[\(cmp.index)]")
                aCircs[cmp.index].eval(tm: tm)
            default:
                break
            }
        }

        if self.parent != nil {
            for prt in self.oPrts {
                let nd = self.nodes[prt.intlIndx]
                if let range = prt.extlBitRange {
                    self.parent!.setNodeBits(prt.node, msb: range.msb, lsb: range.lsb, val: nd.node.value, tm: nd.updTm,
                                             launched: nd.launched)
                } else if let bitIdx = prt.extlBitIndex {
                    self.parent!.setNodeBit(prt.node, bitIndex: bitIdx, bitVal: nd.node.value, tm: nd.updTm,
                                            launched: nd.launched)
                } else {
                    self.parent!.setNode(prt.node, val: nd.node.value, tm: nd.updTm, launched: nd.launched)
                }
            }
        }
    }

    func resolveCircPort(port: Port, circuit: Circuit) -> PortDef {
        switch port {

        case let .node(pName, nodeRef):

            switch nodeRef {

            case let .name(name):
                let extlIndx = circuit.nodeLU[name]!
                let intlIndx = self.nodeLU[pName]!

                let nbits = circuit.nodes[extlIndx].node.nbits

                let prtDef = PortDef(
                    port: pName,
                    node: name,
                    nbits: nbits,
                    intlIndx: intlIndx,
                    extlIndx: extlIndx
                    )

                return prtDef

            case let .supply(val):
                switch val {
                case 0: return PortDef(port: pName, node: "VSS", nbits: 1, intlIndx: 1000000)
                case 1: return PortDef(port: pName, node: "VDD", nbits: 1, intlIndx: 1000001)
                default: preconditionFailure("Invalid supply value: \(val)")
                }
            }

        case .segmented:
            // Segmented (multi-slice) sub-circuit boundary port connections are not
            // supported: no circuit in the library uses this today, and the PortDef
            // this used to produce (node: "", nbits: 0, extlIndx: -1) was never a
            // usable value — nothing downstream ever read it.
            preconditionFailure("resolveCircPort: segmented sub-circuit port connections are not supported")

        default: preconditionFailure("Only .node or .segmented enums allowed fof Circuit Cmps")

        }
    }

    func resolveCircPort(port: OutPort, circuit: Circuit) -> PortDef {
        switch port {

        case let .port(pName, nName):
            let extlIndx = circuit.nodeLU[nName]!
            let intlIndx = self.nodeLU[pName]!
            let nbits = circuit.nodes[extlIndx].node.nbits
            return PortDef(port: pName, node: nName, nbits: nbits, intlIndx: intlIndx, extlIndx: extlIndx)

        default: preconditionFailure("Only .node enum allowed fof Circuit OutPort")

        }
    }
}

extension Circuit {
    // Build from a CircDef YAML (Verilog-derived)
    public static func make(fromSubcircYAML yaml: String) throws -> Circuit {
        // Decode the high-level structure
        var file = try YAMLDecoder().decode(CircDef.self, from: yaml)

        // Build the [String: ArryVal] dict that MakeCircuit expects
        let circDct = file.toCircuitDict()

        // Extract nodes from circDct["nodes"] exactly as fromYAML does
        guard let nodesVal = circDct["nodes"],
              case let .nodes(nodesArray) = nodesVal
        else {
            preconditionFailure("No 'nodes' entry for subcircuit \(file.module)")
        }

        var nodeLU: [String: Int] = [:]
        var nodes: [Nod] = []

        for (i, node) in nodesArray.enumerated() {
            switch node {
            case .name(let s):
                nodeLU[s] = i
                nodes.append(Nod(s))

            case .def(let def):
                nodeLU[def.name] = i
                nodes.append(Nod(def.name))
            }
        }

        // Minimal Circuit with nodes + nodeLU
        let circuit = Circuit(nodes: nodes, nodeLU: nodeLU, cmpRefs: [], evalOrder: [])
        circuit.module = file.module
        circuit.kind   = file.kind

        // Wire in all ports and components
        circuit.wireFromDict(file.module, circDct: circDct)

        // Initialize evalOrder if needed
        if circuit.evalOrder.isEmpty {
            initializeCmpCnts(circuit)
        }
        precondition(!circuit.evalOrder.isEmpty, "Circuit must have a non-empty evalOrder")

        if circuit.parms.contains(Parm(name: "circuit", value: .str("sync"))) {
            circuit.sync = true
        }

        return circuit
    }
}

extension Circuit {
    public func setChngWtchs(_ cirDf: CircDef) {
        if self.alwaysStates.isEmpty {
            return
        }

        for (indx, blk) in cirDf.alwaysBlcks.enumerated() {
            alwaysStates[indx].chngWtchs = []
            let snstvs = blk.snstvs!
            if snstvs.isEmpty {
                self.alwysNoSns.append(indx)
                self.alwysStk.append(indx)
            } else if !snstvs.contains(where: {
                if case .edgePos = $0 { return true }
                if case .edgeNeg = $0 { return true }
                return false
            }) {
                // A combinational block runs once at start-up, as Verilog's
                // x -> initial-value changes at time 0 trigger it. Values here
                // start at 0, so DG_DES_3X2's `always @(D or STATE) ENBL =
                // (D != STATE)` never ran with D = 0 and the initial STATE = 1:
                // ENBL stayed 0 and the first falling edge kept STATE = 1
                // (TST_DES_3X2, 2026-10-28).
                self.alwysStk.append(indx)
            }
            var st = alwaysStates[indx]
            for sns in snstvs {
                switch sns {
                case .edgePos(let nd_nm):
                    let ndIndx = self.nodeLU[nd_nm]!
                    let curVal = self.nodes[ndIndx].node.value
                    let wtch = SensWatch(node: ndIndx,
                        value: curVal, edge: .posedge, alwysIndx: indx)
                    st.chngWtchs!.append(wtch)
                    self.snstvLU[ndIndx, default: []].append(wtch)
                case .edgeNeg(let nd_nm):
                    let ndIndx = self.nodeLU[nd_nm]!
                    let curVal = self.nodes[ndIndx].node.value
                    let wtch = SensWatch(node: self.nodeLU[nd_nm]!,
                        value: curVal, edge: .negedge, alwysIndx: indx)
                    st.chngWtchs!.append(wtch)
                    self.snstvLU[ndIndx, default: []].append(wtch)
                case .all(let nd_nm):
                    let ndIndx = self.nodeLU[nd_nm]!
                    let curVal = self.nodes[ndIndx].node.value
                    let wtch = SensWatch(node: ndIndx,
                        value: curVal, edge: .all, alwysIndx: indx)
                    st.chngWtchs!.append(wtch)
                    self.snstvLU[ndIndx, default: []].append(wtch)
                case .level(let nd_nm):
                    let ndIndx = self.nodeLU[nd_nm]!
                    let curVal = self.nodes[ndIndx].node.value
                    let wtch = SensWatch(node: ndIndx,
                        value: curVal, edge: .level, alwysIndx: indx)
                    st.chngWtchs!.append(wtch)
                    self.snstvLU[ndIndx, default: []].append(wtch)
                }
            }
            alwaysStates[indx] = st
        }
    }
}

extension Circuit {
    func simVrlgInits(ctx: inout Context) {
        // print("Entered simulateInit() to simulate \(self.name)")
        dbg("= module: \(self.module),name: \(self.name)")
        ctx.circDef = self.instanceCircDef ?? Glbls.circDef(for: self.module)!
        self.attachBehavior(from: ctx.circDef)

        let startDepth = ctx.stack.count

        // runAllInitBlcks(on: &circuit, ctx: &ctx)
        ctx.circ = self
        if !self.initStates.isEmpty {
            self.runAllInitBlcks(ctx: &ctx)
        }
        // Continuous assigns no longer run here unconditionally — they're
        // dispatched via evalOrder (Kahn's-algorithm order) in eval(),
        // which runs immediately after simVrlgInits within the same first
        // eval() call, so the initial values still get established before
        // anything else in that call reads them.

        precondition(ctx.stack.count == startDepth,
                    "Stack leak")
        self.initialized = true
    }

    func simVrlgAlwys(ctx: inout Context) {
        // print("Entered simVrlgAlwys() to simulate module: \(ctx.circ!.module) named \(ctx.circ!.name)")
        dbg("= module: \(ctx.circ!.module), name: \(ctx.circ!.name)")
        // circuit.attachBehavior(from: ctx.circDef)

        let startDepth = ctx.stack.count

        // Continuous assigns are not re-run here. A node written by an always
        // block never gets a structural nodeDrvr (setNode doesn't set one),
        // so it adds no ordering edge for the assigns reading it
        // (initializeCmpCnts). They are re-run by the caller, Circuit.eval,
        // after this returns, while that changes something (since b857af8:
        // a latch's `assign QP = STR` must follow `STR <= #d D` at once).
        // See CircDef.md Part 4 and SIMULATION_ALGORITHM.md §7.3.

        // A work list, not `for ... in alwysStk`: a for-in walks a copy taken
        // when the loop starts, so a block woken by another block's
        // non-blocking update (DG_DER_3X2: `STATE <= D` wakes
        // `always @(D or STATE) ENBL = ...`) was never run, and the caller
        // then cleared the stack. Verilog runs it in the same timestep.
        var next = 0
        while next < self.alwysStk.count {
            precondition(next < 1000, "\(self.module): more than 1000 always-block runs in one "
                         + "timestep: blocks keep waking each other")
            let alwysIndx = self.alwysStk[next]
            next += 1
            self.runAlwysBlck(alwysIndx, ctx: &ctx)
        }


        // self.runAllAlwaysBlcks(ctx: &ctx)
        precondition(ctx.stack.count == startDepth,
                    "Stack leak")
    }
}

extension Circuit {
    // Runs a single continuous-assign block's already-compiled bytecode.
    // Called from evalOrder dispatch (Kahn's-algorithm order) at the
    // .assgnBlk case, once per assign, instead of runAllAssignBlcks'
    // former "run every assign, unconditionally, in declaration order"
    // sweep — see CircDef.md for why.
    func runAssignBlck(_ i: Int, ctx: inout Context) {
        let def = ctx.circDef
        let assgnBlk = def.assgnBlcks[i]
        ctx.behavIdx = BehavBlockKind.assgnBlock(i)
        let savedCode  = ctx.code
        let savedStack = ctx.stack
        ctx.code  = assgnBlk.code
        ctx.stack = []
        self.asgnReadTm = Int.min
        self.asgnReadLaunched = false
        run(ctx: &ctx)
        ctx.code  = savedCode
        ctx.stack = savedStack
    }
}

extension Circuit {
    func runAllInitBlcks(ctx: inout Context) {
        let def = ctx.circDef
        let circuit = ctx.circ!

        for (i, initBlk) in def.initBlcks.enumerated() {
            ctx.behavIdx = .initBlock(i)

            // Load this block's code and private stack into the Context
            ctx.code = initBlk.code
            ctx.stack = circuit.initStates[i].stack

            // Execute the block's instructions
            run(ctx: &ctx)

            // Save back the updated stack
            circuit.initStates[i].stack = ctx.stack

            ctx.behavIdx = nil
        }
    }
}

extension Circuit {
    func runAllAlwaysBlcks(ctx: inout Context) {
        let def = ctx.circDef
        let circuit = ctx.circ!

        for (i, alwaysBlk) in def.alwaysBlcks.enumerated() {

            if !ctx.circ!.alwaysStates[i].noblk.isEmpty {
            
            }
            ctx.behavIdx = .alwaysBlock(i)

            ctx.code = alwaysBlk.code
            ctx.stack = circuit.alwaysStates[i].stack

            run(ctx: &ctx)

            circuit.alwaysStates[i].stack = ctx.stack

            ctx.behavIdx = nil
        }
        writeNonBlocking(ctx: &ctx)
    }
}

extension Circuit {
    func runAlwysBlck(_ indx: Int, ctx: inout Context) {
        let def = ctx.circDef
        let circuit = ctx.circ!
        let alwysBlck = def.alwaysBlcks[indx]
        var alwysSt = circuit.alwaysStates[indx]

        ctx.behavIdx = .alwaysBlock(indx)

        ctx.code = alwysBlck.code
        ctx.stack = alwysSt.stack

        // Only set isEdgeTriggered for clocked (posedge/negedge) always blocks.
        // Combinational blocks (edge: all/level) must read the current value of
        // nodes updated in the same cycle, even if their updTm is a future timestamp.
        let hasClockEdge = alwysBlck.snstvs?.contains(where: {
            if case .edgePos = $0 { return true }
            if case .edgeNeg = $0 { return true }
            return false
        }) ?? false
        ctx.isEdgeTriggered = hasClockEdge
        self.asgnReadTm = Int.min
        self.asgnReadLaunched = false
        // A clocked block acts at the clock edge: run it at the time its
        // trigger changed, so readNode returns every input as it was at the
        // edge (Nod.value(at:)) and its non-blocking updates are scheduled
        // from the edge -- independent of where it falls in evalOrder or
        // which pass of the sweep it fires in.
        // A combinational block acts when the change that woke it happened,
        // if that is after the sweep time: in a sync cell the sweep time is
        // the half-period boundary, and DG_TDER_6X2's
        // `always @(L0_IN or STATE) ENBL = ...`, woken by L0_IN at 166 ps,
        // stamped ENBL at 100 ps -- before the 124 ps change it follows
        // (TST_CNTRM8, 2026-10-28).
        let sweepTm = ctx.simTime
        let trigTm = circuit.alwaysStates[indx].trigTm
        if hasClockEdge { ctx.simTime = trigTm } else if trigTm > sweepTm { ctx.simTime = trigTm }
        run(ctx: &ctx)
        ctx.simTime = sweepTm
        ctx.isEdgeTriggered = false

        alwysSt.stack = ctx.stack
        ctx.behavIdx = nil
        ctx.writingRegister = hasClockEdge
        writeNonBlocking(ctx: &ctx)
        ctx.writingRegister = false
    }
}

extension Circuit {
    /// Whether the node `i` driven by `ref` gives `ref` an ordering edge to
    /// the node's sinks. A register (sCirc) never does. A child instance does
    /// only if the output port driving the node is reached combinationally
    /// from one of its inputs (PortDeps); an output that changes only from
    /// registers, or from an asynchronous set/reset, is a launch, like a
    /// flip-flop's. So a counter whose outputs all come from its flip-flops
    /// (CNTRE4: QP, QN, and COUT from QN/QP only) breaks a loop through it
    /// (CNTRM8: COUT1 -> NAND1 -> INV1 -> LD -> CNTR1.L) as a flip-flop does.
    func drivesOrdering(ref: CmpRef, node i: Int) -> Bool {
        if ref.kind == .sCirc {
            return false
        }
        if (ref.kind == .vCirc) || (ref.kind == .cCirc) {
            guard ref.index < cCircs.count else { return true }
            let child = cCircs[ref.index]
            let ports = child.oPrts.filter { $0.extlIndx == i }
            if ports.isEmpty { return true }
            let deps = PortDeps.of(child)
            return ports.contains { deps.isCombinational($0.port) }
        }
        return true
    }
}
