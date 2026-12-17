import Foundation

// Which nodes' changes are saved (Circuit.savedNodes, read by saveChng). Without a list: every node.
// With one (SimRun --save-list, from the Sim UI while Save All Nodes is off; designer 2026-12-17): the nodes of the
// top circuit, the listed nodes, and every node inside the listed instances. Only these count for the limit
// Glbls.maxSavedChngs. The simulation itself is the same either way.
public enum SaveList {
    /// The list as given and the paths of it that name nothing; nil: every node is saved. Written to
    /// <module>ChngsInfo.json (saveNodeChngs), since a reader must not take an unsaved node for a quiet one.
    nonisolated(unsafe) public static var paths: [String]? = nil
    nonisolated(unsafe) public static var notFound: [String] = []

    /// Save only `list`: paths of instances or nodes, "X1.ACCM0" or "X1.ACM", optionally with a testbench's
    /// "TB_<top>.<top>." or "<top>." in front and a bit range "[7:0]" behind. A path that names both an instance
    /// and a node selects both.
    public static func apply(_ top: Circuit, _ list: [String]) {
        paths = list
        notFound = []
        setAll(top, [])
        top.savedNodes = nil
        for path in list where !select(top, path) { notFound.append(path) }
    }

    private static func setAll(_ circ: Circuit, _ nodes: Set<Int>?) {
        circ.savedNodes = nodes
        for child in circ.cCircs { setAll(child, nodes) }
    }

    private static func select(_ top: Circuit, _ path: String) -> Bool {
        var segs = path.split(separator: ".").map(String.init)
        if segs.first == "TB_\(top.module)" { segs.removeFirst() }
        if segs.first == top.module { segs.removeFirst() }
        guard let last = segs.popLast() else {          // the top itself: everything
            setAll(top, nil)
            return true
        }
        var circ = top
        for seg in segs {
            guard let child = circ.cCircs.first(where: { $0.name == seg }) else { return false }
            circ = child
        }
        var found = false
        if let child = circ.cCircs.first(where: { $0.name == last }) {
            setAll(child, nil)
            found = true
        }
        let base = last.hasSuffix("]") ? String(last[..<(last.firstIndex(of: "[") ?? last.endIndex)]) : last
        for (i, nd) in circ.nodes.enumerated()
        where nd.name == last || nd.name == base || nd.name.hasPrefix(base + WideNodes.infix) {
            circ.savedNodes?.insert(i)                  // nil (all saved) stays nil
            found = true
        }
        return found
    }
}
