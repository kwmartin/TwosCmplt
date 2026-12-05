// ArchSim: CarrySave's Struct (lib/arch_netlist.py) simulated by the Swift port, Sources/TwosCmplt/ArchStruct.swift
// (200-685 times faster than Python). Called by CarrySave lib/swift_struct.py; documented in CarrySave
// docs/procedures/swift_sim.md.
//   ArchSim --models            the model names the port simulates, one line, space-separated
//   ArchSim run REQUEST OUT     REQUEST: JSON (format in Sources/TwosCmplt/ArchSimRun.swift); OUT: the result text
//   ArchSim gen [YML ...]       add YML files to the generated set (Resources/archsim_gen.txt) and write
//                               Sources/TwosCmplt/ArchStructGen.swift for the whole set; rebuild afterwards
// Exit status 0: done; 2: a request ArchSim cannot do (message on stderr); a netlist the port cannot read stops
// with a message on stderr (status != 0). Either way CarrySave falls back to Python.
import Foundation
import TwosCmplt

let args = CommandLine.arguments
Glbls.debugOn = false
func fail(_ m: String) -> Never { FileHandle.standardError.write(Data("ArchSim: \(m)\n".utf8)); exit(2) }
if args.count >= 2 && args[1] == "--models" {
    print(ArchStruct.modelNames.joined(separator: " "))
} else if args.count == 4 && args[1] == "run" {
    guard let d = FileManager.default.contents(atPath: args[2]),
          let req = (try? JSONSerialization.jsonObject(with: d)) as? [String: Any] else { fail("cannot read request \(args[2])") }
    guard FileManager.default.createFile(atPath: args[3], contents: nil), let out = FileHandle(forWritingAtPath: args[3]) else {
        fail("cannot write \(args[3])")
    }
    do { try ArchStruct.runRequest(req, out: out) } catch { fail(error.localizedDescription) }
    try? out.close()
} else if args.count >= 2 && args[1] == "gen" {
    do {
        let r = try ArchStruct.generateSet(adding: Array(args.dropFirst(2)))
        print("wrote \(ArchStruct.genFileURL.path): \(r.cells) cells, \(r.lines) lines; set: \(ArchStruct.genListURL.path); rebuild to use it")
    } catch { fail(error.localizedDescription) }
} else {
    fail("usage: ArchSim --models | run REQUEST OUT | gen [YML ...]")
}
