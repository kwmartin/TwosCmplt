// Runs the Swift port of CarrySave's LDI_RSNTR4 model (Sources/TwosCmplt/LdiRsntr4Model.swift), with the flags of
// CarrySave/models/ldi_resonator/ldi_rsntr4_model.py and check_ldi_rsntr4.py:
//   swift run -c release LdiRsntr4                 v2g (g = 4) for every case: out/ldi_rsntr4/<case>_V2G4_X.txt, grow lines
//   swift run -c release LdiRsntr4 --mult          mult24 check, then every g of guard_bits (Python --mult)
//   swift run -c release LdiRsntr4 --sweep         g = sweep.g against B = 24 (Python --sweep)
//   swift run -c release LdiRsntr4 --bench-rule    the stimulus rule against Resources/SimSpcs/TST_LDI_RSNTR3.yml
//   swift run -c release LdiRsntr4 --compare DIR   v2g and measure against a dump of Python's (plan step 3)
//   swift run -c release LdiRsntr4 --check N       gate-level TST_LDI_RSNTR4 against v2g for N periods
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
} else if let i = args.firstIndex(of: "--check") {
    let n = i + 1 < args.count ? Int(args[i + 1]) ?? 300 : 300
    exit(LdiRsntr4.checkCircuit(n) == 0 ? 0 : 1)
} else {
    let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
    LdiRsntr4.runCases(outDir: root.appendingPathComponent("out/ldi_rsntr4"))
}
