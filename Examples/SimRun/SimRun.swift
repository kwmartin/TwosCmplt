import TwosCmplt
import Foundation
import Glibc
import Yams

func errPrint(_ msg: String) {
    let m = msg + "\n"
    _ = m.withCString { Glibc.write(2, $0, m.utf8.count) }
}

func loadConfig(at path: String) throws -> ProjectConfig {
    let url = URL(fileURLWithPath: path)
    let yaml = try String(contentsOf: url, encoding: .utf8)
    return try YAMLDecoder().decode(ProjectConfig.self, from: yaml)
}

@main
struct SimRun {
    static func main() {
        var rawArgs     = CommandLine.arguments
        let rebuildOnly = rawArgs.contains("--rebuild")
        rawArgs = rawArgs.filter { $0 != "--rebuild" }
        // Debug log (debug.log, one line per cell evaluation) off unless --debug, as in LdiRsntr4: on by default
        // (Glbls.debugOn), TST_FILTER_3E wrote 636 MB in 2 minutes and reached only period 300 of 515 (2026-12-06).
        Glbls.debugOn = rawArgs.contains("--debug")
        rawArgs = rawArgs.filter { $0 != "--debug" }

        // Extract optional --spec <path>
        var specPath: String? = nil
        if let idx = rawArgs.firstIndex(of: "--spec"), idx + 1 < rawArgs.count {
            specPath = rawArgs[idx + 1]
            rawArgs.removeSubrange(idx...(idx + 1))
        }

        // Optional --max-chngs N: saved node changes before saving stops at the end of that period (0: no limit);
        // default: Config.yaml maxSavedChngs
        var maxChngs: Int? = nil
        if let idx = rawArgs.firstIndex(of: "--max-chngs"), idx + 1 < rawArgs.count {
            guard let n = Int(rawArgs[idx + 1]), n >= 0 else {
                errPrint("SimRun: --max-chngs needs a whole number >= 0, not '\(rawArgs[idx + 1])'")
                exit(1)
            }
            maxChngs = n
            rawArgs.removeSubrange(idx...(idx + 1))
        }

        // Optional --save-list FILE: a YAML list of instances and nodes; only their changes and the top circuit's
        // are saved (SaveList). Without it, every node's.
        var saveList: [String]? = nil
        if let idx = rawArgs.firstIndex(of: "--save-list"), idx + 1 < rawArgs.count {
            let path = rawArgs[idx + 1]
            do {
                saveList = try YAMLDecoder().decode([String].self, from: String(contentsOfFile: path, encoding: .utf8))
            } catch {
                errPrint("SimRun: --save-list \(path) is not a YAML list of names: \(error)")
                exit(1)
            }
            rawArgs.removeSubrange(idx...(idx + 1))
        }

        guard rawArgs.count >= 2 else {
            errPrint("Usage: SimRun <CircuitName> [/path/to/Config.yaml] [--spec /path/to/spec.yml] [--rebuild] [--debug] [--max-chngs N] [--save-list FILE]")
            exit(1)
        }
        let circuitName = rawArgs[1]
        let configPath  = rawArgs.count >= 3 ? rawArgs[2] : "Config.yaml"

        do {
            Glbls.configs = try loadConfig(at: configPath)
        } catch {
            errPrint("SimRun: failed to load config '\(configPath)': \(error)")
            exit(1)
        }
        Glbls.maxSavedChngs = maxChngs ?? Glbls.configs.maxSavedChngs ?? 0

        guard var circDef = makeCircDef(circuitName) else {
            errPrint("SimRun: failed to build CircDef for '\(circuitName)'")
            exit(1)
        }

        let circuit = circDef.toCircuit()
        if let list = saveList {
            SaveList.apply(circuit, list)
            print("SimRun: saving only the top circuit's nodes and \(list.count - SaveList.notFound.count) listed instances and nodes")
            if !SaveList.notFound.isEmpty {
                print("SimRun: not in the circuit, so not saved: \(SaveList.notFound.joined(separator: ", "))")
            }
        }
        saveDefMap()

        if rebuildOnly {
            exit(0)
        }

        // Remove any TimeSpcs entries for nodes absent from this circuit.
        let permSpecURL = Glbls.simSpcsDir.file(circuitName, ext: "yml")
        cleanSpecFile(at: permSpecURL, knownNodes: Set(circuit.nodeLU.keys))

        let specs: (per: Int, finishTm: Int, tmSpcs: [TimeSpec])
        if let path = specPath {
            specs = loadSpecs(fromURL: URL(fileURLWithPath: path))
        } else {
            specs = loadSpecs(circuitName)
        }
        let clock = ContinuousClock()
        let elapsed = clock.measure {
            _ = simCircuit(circuit, per: specs.per, finishTm: specs.finishTm, tmSpcs: specs.tmSpcs)
        }
        print("Elapsed Time: \(elapsed)")
        saveNodeChngs()
    }
}
