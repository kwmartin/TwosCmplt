// Runs the Swift port of CarrySave's LDI_RSNTR4 model (Sources/TwosCmplt/LdiRsntr4Model.swift), with the flags of
// CarrySave/models/ldi_resonator/ldi_rsntr4_model.py and check_ldi_rsntr4.py:
//   swift run -c release LdiRsntr4                 v2g (g = 4) for every case: out/ldi_rsntr4/<case>_V2G4_X.txt, grow lines
//   swift run -c release LdiRsntr4 --mult          mult24 check, then every g of guard_bits (Python --mult)
//   swift run -c release LdiRsntr4 --sweep         g = sweep.g against B = 24 (Python --sweep)
//   swift run -c release LdiRsntr4 --bench-rule    the stimulus rule against Resources/SimSpcs/TST_LDI_RSNTR3.yml
//   swift run -c release LdiRsntr4 --compare DIR   v2g and measure against a dump of Python's (plan step 3)
//   swift run -c release LdiRsntr4 --check N       gate-level LDI_RSNTR4 against v2g for N periods
//                                                  (LDI_TRACE=A,B,... prints those nodes every period)
//   swift run -c release LdiRsntr4 --mult-gate N [H]  gate-level KM_CS_MULT4 against mult24, N random SIG held H periods
//   swift run -c release LdiRsntr4 --yml CELL      Resources/CircuitLib/CELL.yml as the simulator reads it
//                                                  (buses over 62 bits split into chunks, WideNodes.swift)
import Foundation
import TwosCmplt

let args = CommandLine.arguments
if args.contains("--mult") {
    LdiRsntr4.mult()
} else if args.contains("--sweep") {
    LdiRsntr4.sweep()
} else if let i = args.firstIndex(of: "--compare"), i + 1 < args.count {
    exit(LdiRsntr4.compareDump(URL(fileURLWithPath: args[i + 1])) == 0 ? 0 : 1)
} else if args.contains("--bench-rule") {
    exit(LdiRsntr4.checkBenchRule() == 0 ? 0 : 1)
} else if let i = args.firstIndex(of: "--mult-gate") {
    let n = i + 1 < args.count ? Int(args[i + 1]) ?? 100 : 100
    let hold = i + 2 < args.count ? Int(args[i + 2]) ?? 1 : 1
    exit(LdiRsntr4.checkMult(K: 102902, n: n, hold: hold) == 0 ? 0 : 1)
} else if let i = args.firstIndex(of: "--yml"), i + 1 < args.count {
    print(try getCircYmlStr(named: args[i + 1]))
} else if let i = args.firstIndex(of: "--check") {
    let n = i + 1 < args.count ? Int(args[i + 1]) ?? 300 : 300
    exit(LdiRsntr4.checkCircuit(n) == 0 ? 0 : 1)
} else {
    let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
    LdiRsntr4.runCases(outDir: root.appendingPathComponent("out/ldi_rsntr4"))
}
