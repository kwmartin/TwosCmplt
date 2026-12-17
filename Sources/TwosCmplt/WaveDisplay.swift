// WaveDisplay.swift
import Foundation

// Walk the circuit hierarchy and collect every instance as (circIndxs, module, name).
private func collectInstances(_ circ: Circuit) -> [(circIndxs: [Int], module: String, name: String)] {
    var result = [(circIndxs: circ.indexs, module: circ.module, name: circ.name)]
    for child in circ.cCircs {
        result += collectInstances(child)
    }
    return result
}

/// Write Glbls.nodeChngs to <dumpDir>/<module>Chngs.json when Glbls.saveChngs is
/// true. JSON, not YAML: large Chngs dumps (tens of thousands of entries) made
/// the previous hand-built-YAML-text version and its Python-side readers/writers
/// slow purely from serialization overhead -- see run_sim_ui.py's "Write Yaml"
/// Simulation-menu action for an on-demand human-readable export instead.
public func saveNodeChngs() {
    guard Glbls.saveChngs else { return }
    guard Glbls.configs != nil else {
        print("saveNodeChngs: Glbls.configs not set")
        return
    }
    guard let topCirc = Glbls.topCircuit else {
        print("saveNodeChngs: Glbls.topCircuit is nil")
        return
    }
    let path = Glbls.configs.directories.dumpDir + "\(topCirc.module)Chngs.json"
    do {
        let data = try JSONEncoder().encode(Glbls.nodeChngs)
        try data.write(to: URL(fileURLWithPath: path))
        print("saveNodeChngs: wrote \(Glbls.nodeChngs.count) entries to \(path)")
    } catch {
        print("saveNodeChngs: failed to write \(path): \(error)")
    }
    // <module>ChngsInfo.json: whether saving stopped (Glbls.maxSavedChngs) and where the saved window ends; read by
    // SimLib lib/swift_tb.py saved_window(), which limits sim_compare.py and the power estimate to that window.
    let stopped = Glbls.chngsStopTm >= 0
    let per = Glbls.period
    var info: [String: Any] = ["limit": Glbls.maxSavedChngs, "saved": Glbls.nodeChngs.count,
                               "recorded": Glbls.chngCount, "stopped": stopped, "period_ps": per]
    if let paths = SaveList.paths {             // absent: every node was saved
        info["save_only"] = paths
        info["not_found"] = SaveList.notFound
        if SaveList.keptStopTm >= 0 && per > 0 { info["kept_stop_period"] = SaveList.keptStopTm / per }
    }
    if stopped {
        info["stop_ps"] = Glbls.chngsStopTm
        if per > 0 { info["stop_period"] = Glbls.chngsStopTm / per }
        print("saveNodeChngs: SAVING STOPPED after \(Glbls.maxSavedChngs) changes, at \(Glbls.chngsStopTm) ps"
              + (per > 0 ? " (end of period \(Glbls.chngsStopTm / per))" : "")
              + "; \(Glbls.chngCount) changes simulated in all")
    }
    let infoPath = Glbls.configs.directories.dumpDir + "\(topCirc.module)ChngsInfo.json"
    do {
        let data = try JSONSerialization.data(withJSONObject: info, options: [.sortedKeys])
        try data.write(to: URL(fileURLWithPath: infoPath))
    } catch {
        print("saveNodeChngs: failed to write \(infoPath): \(error)")
    }
}

// Mirrors the map_data shape vcd2swift.py's build_map() produces on the Python
// side: {module: {instances: [{circIndxs, name}], nodes: [{name, nbits}]}}.
private struct MapInstanceJSON: Codable {
    let circIndxs: [Int]
    let name: String
}
private struct MapNodeJSON: Codable {
    let name: String
    let nbits: Int
}
private struct MapEntryJSON: Codable {
    let instances: [MapInstanceJSON]
    let nodes: [MapNodeJSON]
}

/// Write a module-keyed map to <dumpDir>/<module>Map.json when Glbls.saveDefMap
/// is true. Each entry lists circuit instances (circIndxs + name) and the node
/// names from the corresponding CircDef. JSON for the same reason as
/// saveNodeChngs above (Map.json is small, but the two files are always
/// produced/consumed together).
public func saveDefMap() {
    guard Glbls.saveDefMap else { return }
    guard Glbls.configs != nil else {
        print("saveDefMap: Glbls.configs not set")
        return
    }
    guard let topCirc = Glbls.topCircuit else {
        print("saveDefMap: Glbls.topCircuit is nil")
        return
    }

    // Group all circuit instances in the hierarchy by module name.
    var byModule: [String: [(circIndxs: [Int], name: String)]] = [:]
    for inst in collectInstances(topCirc) {
        byModule[inst.module, default: []].append((inst.circIndxs, inst.name))
    }

    var mapData: [String: MapEntryJSON] = [:]
    for (module, insts) in byModule {
        let instances = insts.map { MapInstanceJSON(circIndxs: $0.circIndxs, name: $0.name) }
        var nodes: [MapNodeJSON] = []
        if let def = Glbls.circDef(for: module) {
            nodes = def.nodes.map { MapNodeJSON(name: $0.name, nbits: $0.node.nbits) }
        }
        mapData[module] = MapEntryJSON(instances: instances, nodes: nodes)
    }

    let path = Glbls.configs.directories.dumpDir + "\(topCirc.module)Map.json"
    do {
        let data = try JSONEncoder().encode(mapData)
        try data.write(to: URL(fileURLWithPath: path))
        print("saveDefMap: wrote \(mapData.count) module(s) to \(path)")
    } catch {
        print("saveDefMap: failed to write \(path): \(error)")
    }
}
