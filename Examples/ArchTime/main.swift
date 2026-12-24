// ArchTime: the timing and power simulation of CarrySave lib/tp_sim.py (TimedSim), on the tables CarrySave
// lib/tp_swift.py exports (docs/procedures/timing_power.md in CarrySave; plan step 7).
//
//     ArchTime REQUEST.json RESULT.json
//
// The request holds the flat gate-level graph in topological order, each gate type's truth table, leakage and
// transitions, each flip-flop type's data, and per period the inputs of its two halves. This program does
// TimedSim.step's arithmetic in the same order, so times and energies equal Python's to rounding; it shares no code
// with ArchSim / ArchStruct. Errors print "MissingData: ..." or "ModelTableMismatch: ..." and exit 1.
import Foundation

// ---- request ----
struct TransJ: Decodable { let key: Int; let sw: [Int]; let dly: [Double]; let dlyOut: [[Double]?]; let c: [Double] }
struct GateJ: Decodable {
  let name: String; let nin: Int; let nout: Int; let loads: [Double]; let truth: [Int]; let leak: [Double?]
  let tau: Double; let oneHot: [Int]; let rank: [Int]; let trans: [TransJ]
}
struct FlopJ: Decodable {
  let name: String; let next: Int; let pD: Int; let pT: Int; let pL: Int; let pJ: Int; let pK: Int; let ck: Int; let clr: Int; let alEn: Int
  let alVal: Int; let initPin: Int; let initVal: Int; let gated: Bool; let cState: Double; let cClkb: Double
  let leak: Double; let hold: Double; let data: [Int]; let dataNames: [String]; let setup: [[Double]]
}
struct LeafJ: Decodable {
  let name: String; let flop: Bool; let type: Int; let ins: [Int]; let outs: [Int]; let pol: [Int]
  let tcq: [[Double?]]; let cl: [Double]; let meanCl: Double?; let sym: String
}
struct PeriodJ: Decodable { let a: [String]; let b: [String]; let t: [Double?]; let sa: Int; let sb: Int }
struct F3J: Decodable { let name: String; let nets: [Int] }
struct Req: Decodable {
  let per: Double; let hv2: Double; let nNets: Int; let netNames: [String]; let load: [Double]; let const: [[Int]]
  let inputs: [[Int]]; let nBuses: Int; let gates: [GateJ]; let flops: [FlopJ]; let leaves: [LeafJ]
  let outputs: [Int]; let periods: [PeriodJ]; let sta: [[[Double?]]]; let f3: [F3J]
}

struct SimError: Error { let kind: String; let msg: String }
func missing(_ m: String) -> SimError { SimError(kind: "MissingData", msg: m) }

// ---- compiled types: flat buffers, allocated once (the process ends after one run), so the loop over gates does no
// reference counting and no allocation ----
func buf<T>(_ n: Int, _ x: T) -> UnsafeMutablePointer<T> {
  let p = UnsafeMutablePointer<T>.allocate(capacity: max(n, 1)); p.initialize(repeating: x, count: max(n, 1)); return p
}
func buf<T>(_ a: [T]) -> UnsafeMutablePointer<T> {
  let p = UnsafeMutablePointer<T>.allocate(capacity: max(a.count, 1))
  for (i, x) in a.enumerated() { (p + i).initialize(to: x) }
  return p
}

// SimLib lib/gate_table.py at_load on nL values at p: straight lines between measured loads, the last segment's
// line beyond them
@inline(__always) func atLoad(_ vals: UnsafePointer<Double>, _ loads: UnsafePointer<Double>, _ n: Int, _ x: Double) -> Double {
  var i = 1
  while i < n {
    if x <= loads[i] || i == n - 1 {
      let a = loads[i - 1], b = loads[i]
      return vals[i - 1] + (vals[i] - vals[i - 1]) * (x - a) / (b - a)
    }
    i += 1
  }
  return vals[0]
}

final class Gate {
  let name: String
  let nin: Int, nout: Int, nL: Int, tau: Double, ohMask: Int, hasOH: Bool
  let truth: UnsafeMutablePointer<Int>, leak: UnsafeMutablePointer<Double>, rank: UnsafeMutablePointer<Int>
  let loads: UnsafeMutablePointer<Double>
  let dense: UnsafeMutablePointer<Int32>   // transition index by key (old << nin | new), -1: none; nin <= 8
  var sparse: [Int: Int] = [:]
  // per transition k: c at nL loads (c + k nL), dly (dly + k nL; NaN if none), switching outputs swF[swOff[k] ..<
  // swOff[k + 1]], own delay of output o at ownF + ownOff[k nout + o] (-1: none)
  let c: UnsafeMutablePointer<Double>, dly: UnsafeMutablePointer<Double>
  let swOff: UnsafeMutablePointer<Int>, swF: UnsafeMutablePointer<Int>
  let ownOff: UnsafeMutablePointer<Int>, ownF: UnsafeMutablePointer<Double>

  init(_ j: GateJ) throws {
    name = j.name; nin = j.nin; nout = j.nout; nL = j.loads.count; tau = j.tau
    loads = buf(j.loads); truth = buf(j.truth); leak = buf(j.leak.map { $0 ?? Double.nan }); rank = buf(j.rank)
    ohMask = j.oneHot.reduce(0) { $0 | (1 << $1) }; hasOH = !j.oneHot.isEmpty
    let nT = j.trans.count
    if nin <= 8 { dense = buf(1 << (2 * nin), Int32(-1)) } else { dense = buf(1, Int32(-1)) }
    c = buf(nT * nL, Double.nan); dly = buf(nT * nL, Double.nan)
    swOff = buf(nT + 1, 0); ownOff = buf(nT * nout, -1)
    var sw: [Int] = [], own: [Double] = []
    for (k, t) in j.trans.enumerated() {
      if nin <= 8 { dense[t.key] = Int32(k) } else { sparse[t.key] = k }
      guard t.c.count == nL, t.dly.isEmpty || t.dly.count == nL else {
        throw missing("\(j.name): a transition's c_fF or dly_ps does not have one value per load")
      }
      for i in 0..<nL { c[k * nL + i] = t.c[i] }
      for i in 0..<t.dly.count { dly[k * nL + i] = t.dly[i] }
      sw += t.sw; swOff[k + 1] = sw.count
      for (o, x) in t.dlyOut.enumerated() {
        if let x = x, !x.isEmpty {
          guard x.count == nL else { throw missing("\(j.name): a dly_out_ps does not have one value per load") }
          ownOff[k * nout + o] = own.count; own += x
        }
      }
    }
    swF = buf(sw); ownF = buf(own)
  }
  @inline(__always) func lookup(_ old: Int, _ new: Int) -> Int {
    let key = (old << nin) | new
    return nin <= 8 ? Int(dense[key]) : (sparse[key] ?? -1)
  }
  func keyText(_ old: Int, _ new: Int) -> String {
    let s = { (x: Int) in (0..<self.nin).map { String((x >> $0) & 1) }.joined(separator: " ") }
    return "\(s(old)) -> \(s(new))"
  }
}

let IN = 0, SW = 1, LK = 2, CK = 3

final class Sim {
  let r: Req
  let gates: [Gate]
  let per: Double, hv2: Double
  let nLeaves: Int, nNets: Int
  // leaves, flat: inputs lIns[lInOff[i] ..< lInOff[i + 1]], outputs lOuts[...] with their loads lCl
  let lFlop: UnsafeMutablePointer<Bool>, lType: UnsafeMutablePointer<Int>, lMean: UnsafeMutablePointer<Double>
  let lInOff: UnsafeMutablePointer<Int>, lIns: UnsafeMutablePointer<Int>
  let lOutOff: UnsafeMutablePointer<Int>, lOuts: UnsafeMutablePointer<Int>, lCl: UnsafeMutablePointer<Double>
  let load: UnsafeMutablePointer<Double>
  var v: UnsafeMutablePointer<UInt8>, old: UnsafeMutablePointer<UInt8>
  let q: UnsafeMutablePointer<UInt8>, qInit: UnsafeMutablePointer<Bool>, pend: UnsafeMutablePointer<Int>
  let tStamp: UnsafeMutablePointer<Int>, tVal: UnsafeMutablePointer<Double>
  var tList: [Int] = [], halfId = 0
  // skipping unchanged gates (TpJulia d182283): per gate leaf the leakage of one half in its current input
  // state (NaN = not known); fan-out, net n drives leaves fo[foOff[n] ..< foOff[n + 1]]; dStamp[li] ==
  // halfId when one of leaf li's inputs has changed in this half
  let lkHalf: UnsafeMutablePointer<Double>, foOff: UnsafeMutablePointer<Int>, fo: UnsafeMutablePointer<Int>
  let dStamp: UnsafeMutablePointer<Int>
  let last: UnsafeMutablePointer<Double>
  var t0 = 0.0, period = 0
  // scratch of one gate: its changes (time, input), transition steps (time, state), output times
  let chT: UnsafeMutablePointer<Double>, chP: UnsafeMutablePointer<Int>
  let stT: UnsafeMutablePointer<Double>, stS: UnsafeMutablePointer<Int>, outT: UnsafeMutablePointer<Double>
  // acc
  var eInputs = 0.0, eGates = 0.0, eFlops = 0.0, eFlopNets = 0.0, eLeak = 0.0
  var nTrans = 0, nGrouped = 0, nFallback = 0, nGlitch = 0, nHeld = 0, nMerged = 0
  let leafE: UnsafeMutablePointer<Double>, leafTouched: UnsafeMutablePointer<Bool>
  var symIdx: [String: Int] = [:], syms: [String] = []
  let byCell: UnsafeMutablePointer<Double>, cellTouched: UnsafeMutablePointer<Bool>, leafSym: UnsafeMutablePointer<Int>
  var setup: [(Double, Int, Int)?], hold: [(Double, Int, Int)?]
  // results
  var late: [(Double, Int)], tRows: [Double] = [], outside = 0, f3: [[String]] = []
  var outTA: [Double]
  // --changes (CarrySave tools/arch_run.py timed waveforms): every net's value after power-up and each net change
  // (period, half, net, ps in the period), as tools/tp_run.py python_loop's net_changes
  var rec = false, chInit: [UInt8] = [], chEv: [(Int, Int, Int, Double)] = []

  init(_ r: Req) throws {
    self.r = r
    gates = try r.gates.map { try Gate($0) }
    per = r.per; hv2 = r.hv2; nLeaves = r.leaves.count; nNets = r.nNets
    var ins: [Int] = [], outs: [Int] = [], cl: [Double] = [], inOff = [0], outOff = [0], sy: [Int] = []
    for lf in r.leaves {
      ins += lf.ins; inOff.append(ins.count)
      outs += lf.outs; outOff.append(outs.count)
      cl += lf.flop ? [Double](repeating: 0, count: lf.outs.count) : lf.cl
      if symIdx[lf.sym] == nil { symIdx[lf.sym] = syms.count; syms.append(lf.sym) }
      sy.append(symIdx[lf.sym]!)
    }
    lFlop = buf(r.leaves.map { $0.flop }); lType = buf(r.leaves.map { $0.type })
    lMean = buf(r.leaves.map { $0.meanCl ?? Double.nan })
    lInOff = buf(inOff); lIns = buf(ins); lOutOff = buf(outOff); lOuts = buf(outs); lCl = buf(cl)
    load = buf(r.load)
    v = buf(nNets, UInt8(0)); old = buf(nNets, UInt8(0))
    q = buf(nLeaves, UInt8(0)); qInit = buf(nLeaves, false); pend = buf(nLeaves, -1)
    tStamp = buf(nNets, 0); tVal = buf(nNets, 0.0); last = buf(nNets, -Double.infinity)
    var off = [Int](repeating: 0, count: nNets + 1)
    for n in ins { off[n + 1] += 1 }
    for n in 0..<nNets { off[n + 1] += off[n] }
    var f = [Int](repeating: 0, count: max(1, ins.count)), pos = off
    for li in 0..<r.leaves.count {
      for i in inOff[li]..<inOff[li + 1] { f[pos[ins[i]]] = li; pos[ins[i]] += 1 }
    }
    lkHalf = buf(nLeaves, Double.nan); foOff = buf(off); fo = buf(f); dStamp = buf(nLeaves, 0)
    let mi = max(1, r.gates.map { $0.nin }.max() ?? 1), mo = max(1, r.gates.map { $0.nout }.max() ?? 1)
    chT = buf(mi, 0.0); chP = buf(mi, 0)
    stT = buf(mi + 2, 0.0); stS = buf(mi + 2, 0); outT = buf(mo, Double.nan)
    leafE = buf(4 * (nLeaves + 1), 0.0); leafTouched = buf(nLeaves + 1, false)
    byCell = buf(syms.count, 0.0); cellTouched = buf(syms.count, false); leafSym = buf(sy)
    setup = Array(repeating: nil, count: nLeaves); hold = Array(repeating: nil, count: nLeaves)
    late = Array(repeating: (-1.0, -1), count: r.outputs.count)
    outTA = [Double](repeating: .nan, count: r.outputs.count)
  }

  @inline(__always) func addLeaf(_ i: Int, _ k: Int, _ x: Double) {
    leafTouched[i] = true; leafE[4 * i + k] += x
  }
  @inline(__always) func inT(_ n: Int) -> Bool { tStamp[n] == halfId }
  @inline(__always) func setT(_ n: Int, _ x: Double) {
    if tStamp[n] != halfId {
      tStamp[n] = halfId; tList.append(n)
      for j in foOff[n]..<foOff[n + 1] { dStamp[fo[j]] = halfId }
    }
    tVal[n] = x
  }
  @inline(__always) func state(_ a: UnsafeMutablePointer<UInt8>, _ li: Int) -> Int {
    var s = 0
    let b = lInOff[li]
    for i in 0..<(lInOff[li + 1] - b) { s |= Int(a[lIns[b + i]]) << i }
    return s
  }

  /// A bus value given as hex text, as 64-bit words, the lowest first: a bus may have any width.
  static func words(_ hex: String) -> [UInt64] {
    var out: [UInt64] = [], rest = Substring(hex)
    while !rest.isEmpty {
      guard let w = UInt64(rest.suffix(16), radix: 16) else { fatalError("input value \(hex): not a hex number") }
      out.append(w); rest = rest.dropLast(16)
    }
    return out
  }

  func setInputs(_ hex: [String], _ h: Int) {
    let vals = hex.map(Self.words)
    for i in 0..<nNets { v[i] = 0 }
    for c in r.const { v[c[0]] = UInt8(c[1]) }
    for x in r.inputs {
      v[x[0]] = x[3] == 1 ? UInt8(h) : (x[2] >> 6) < vals[x[1]].count ? UInt8((vals[x[1]][x[2] >> 6] >> UInt64(x[2] & 63)) & 1) : 0
    }
  }

  // TimedSim._flop_q; prev: the half before (nil at the first power-up half); timed: t of this half is known
  func flopQ(_ li: Int, _ ft: FlopJ, prev: UnsafeMutablePointer<UInt8>?, timed: Bool) -> (UInt8, Bool) {
    var qq = q[li]
    var loaded = false
    let ins = lIns + lInOff[li]
    let ck = ft.ck >= 0 ? ins[ft.ck] : -1
    if ck >= 0, let p = prev, p[ck] == 1, v[ck] == 0 {
      let tck = timed && inT(ck) ? tVal[ck] : 0.0
      let atEdge = { (n: Int) -> UInt8 in (timed && self.inT(n) && self.tVal[n] > tck) ? p[n] : self.v[n] }
      switch ft.next {
      case 0: qq = p[ins[ft.pD]]
      case 1: qq = qq ^ p[ins[ft.pT]]
      case 2: qq = p[ins[ft.pL]] != 0 ? p[ins[ft.pD]] : qq
      case 4: qq = p[ins[ft.pL]] != 0 ? p[ins[ft.pD]] : qq ^ p[ins[ft.pT]]   // load_toggle
      default: qq = qq != 0 ? (p[ins[ft.pK]] ^ 1) : p[ins[ft.pJ]]   // jk: Q ? ~K : J (lib/tp_sim.py NEXT)
      }
      if ft.clr >= 0 && atEdge(ins[ft.clr]) != 0 { qq = 0 }
      if ft.alEn >= 0 && atEdge(ins[ft.alEn]) != 0 { qq = atEdge(ins[ft.alVal]) }
      loaded = true
    }
    if ft.clr >= 0 && v[ins[ft.clr]] != 0 { qq = 0 }
    if ft.alEn >= 0 && v[ins[ft.alEn]] != 0 { qq = v[ins[ft.alVal]] }
    return (qq, loaded)
  }

  @inline(__always) func gateOut(_ li: Int, _ g: Gate, _ s: Int) throws {
    let bits = g.truth[s]
    if bits < 0 { throw missing("\(r.leaves[li].name) (\(g.name)): input state \(s) not in the gate table") }
    let b = lOutOff[li]
    for k in 0..<(lOutOff[li + 1] - b) { v[lOuts[b + k]] = UInt8((bits >> k) & 1) }
  }

  func setFlopOuts(_ li: Int, _ qq: UInt8) {
    let lf = r.leaves[li], b = lOutOff[li]
    for k in 0..<lf.outs.count { v[lOuts[b + k]] = lf.pol[k] == 1 ? qq : 1 - qq }
  }

  func endPowerUpHalf() { swap(&v, &old) }

  func powerUp(_ vals: [String]) throws {
    for h in 0..<2 {
      setInputs(vals, h)
      for li in 0..<nLeaves {
        if lFlop[li] {
          let ft = r.flops[lType[li]]
          if !qInit[li] {
            q[li] = ft.initPin >= 0 ? v[lIns[lInOff[li] + ft.initPin]] : UInt8(ft.initVal); qInit[li] = true
          }
          q[li] = flopQ(li, ft, prev: h == 0 ? nil : old, timed: false).0
          setFlopOuts(li, q[li])
        } else {
          let g = gates[lType[li]]
          let s = state(v, li)
          if g.hasOH && (s & g.ohMask).nonzeroBitCount != 1 {
            throw missing("\(r.leaves[li].name) (\(g.name)): selects not one-hot at power-up; no start value for its output")
          }
          try gateOut(li, g, s)
          lkHalf[li] = g.leak[s] * per / 2 * 1e-6
        }
      }
      endPowerUpHalf()
    }
    period = 0
  }

  // (internal, switching) energy of transition k at leaf li (tp_cells.Gate.energy_parts_fJ)
  @inline(__always) func energyParts(_ g: Gate, _ k: Int, _ li: Int) -> (Double, Double) {
    let c = g.c + k * g.nL
    let s0 = g.swOff[k], s1 = g.swOff[k + 1]
    if s0 == s1 { return (hv2 * atLoad(c, g.loads, g.nL, lMean[li]), 0.0) }
    let cl = lCl + lOutOff[li]
    let c0 = c[0]
    var sum = 0.0
    for x in s0..<s1 { sum += atLoad(c, g.loads, g.nL, cl[g.swF[x]]) - c0 }
    let e = hv2 * (c0 + sum / Double(s1 - s0))
    let ei = hv2 * c[0]
    return (ei, e - ei)
  }

  // delay of transition k at leaf li to output o (tp_cells.Gate.delay_ps)
  @inline(__always) func delay(_ g: Gate, _ k: Int, _ li: Int, _ o: Int) -> Double {
    let cl = lCl + lOutOff[li]
    let own = g.ownOff[k * g.nout + o]
    if own >= 0 { return atLoad(g.ownF + own, g.loads, g.nL, cl[o]) }
    let s0 = g.swOff[k], s1 = g.swOff[k + 1]
    var mx = cl[g.swF[s0]]
    for x in (s0 + 1)..<s1 where cl[g.swF[x]] > mx { mx = cl[g.swF[x]] }
    return atLoad(g.dly + k * g.nL, g.loads, g.nL, mx)
  }

  func half(_ vals: [String], _ tin: [Double?], _ h: Int) throws {
    let tStart = h == 0 ? 0.0 : per / 2
    setInputs(vals, h)
    halfId += 1; tList.removeAll(keepingCapacity: true)
    for x in r.inputs where old[x[0]] != v[x[0]] {
      let n = x[0]
      if x[3] == 1 { setT(n, tStart) } else {
        guard let tt = tin[x[1]] else { throw missing("input \(r.netNames[n]): no change time") }
        setT(n, tt)
      }
      eInputs += hv2 * load[n]
      addLeaf(nLeaves, SW, hv2 * load[n])
    }
    for li in 0..<nLeaves {
      if lFlop[li] { try flopHalf(li, h); continue }
      let base = pend[li]
      if base < 0 && dStamp[li] != halfId && !lkHalf[li].isNaN {
        // no input changed this half: outputs and leakage as before (TpJulia d182283)
        let el = lkHalf[li]
        for k in lOutOff[li]..<lOutOff[li + 1] { v[lOuts[k]] = old[lOuts[k]] }
        eLeak += el; addLeaf(li, LK, el)
        continue
      }
      let g = gates[lType[li]]
      let ins = lIns + lInOff[li]
      let s = state(v, li)
      if g.hasOH && (s & g.ohMask).nonzeroBitCount != 1 {
        if base < 0 { pend[li] = state(old, li) }
        let ob = lOutOff[li]
        for k in ob..<lOutOff[li + 1] { v[lOuts[k]] = old[lOuts[k]] }
        let el = g.leak[pend[li]] * per / 2 * 1e-6
        if el.isNaN { throw missing("\(r.leaves[li].name) (\(g.name)): no leakage for state \(pend[li])") }
        eLeak += el; addLeaf(li, LK, el); nHeld += 1
        continue
      }
      try gateOut(li, g, s)
      let el = g.leak[s] * per / 2 * 1e-6
      if el.isNaN { throw missing("\(r.leaves[li].name) (\(g.name)): no leakage for state \(s)") }
      eLeak += el; addLeaf(li, LK, el); lkHalf[li] = el
      var cur: Int
      var nc = 0
      if base >= 0 {
        pend[li] = -1
        cur = base
        for i in 0..<g.nin where ((s >> i) & 1) != ((base >> i) & 1) {
          chT[nc] = inT(ins[i]) ? tVal[ins[i]] : tStart; chP[nc] = i; nc += 1
        }
      } else {
        cur = state(old, li)
        for i in 0..<g.nin where inT(ins[i]) { chT[nc] = tVal[ins[i]]; chP[nc] = i; nc += 1 }
      }
      if nc == 0 { continue }
      if nc > 1 {                                   // sorted by (time, pin name), as Python's tuples
        for k in 1..<nc {
          let t = chT[k], p = chP[k]
          var j = k - 1
          while j >= 0 && (chT[j] > t || (chT[j] == t && g.rank[chP[j]] > g.rank[p])) {
            chT[j + 1] = chT[j]; chP[j + 1] = chP[j]; j -= 1
          }
          chT[j + 1] = t; chP[j + 1] = p
        }
      }
      for o in 0..<g.nout { outT[o] = .nan }
      var e = 0.0, i = 0
      @inline(__always) func put(_ m: Int, _ p: Int) -> Int { (m & ~(1 << p)) | (Int(v[ins[p]]) << p) }
      while i < nc {
        var gn = 1
        while i + gn < nc && chT[i + gn] <= chT[i] + g.tau { gn += 1 }
        var tgt = cur
        for k in i..<(i + gn) { tgt = put(tgt, chP[k]) }
        var tRef = chT[i]
        while g.hasOH && (tgt & g.ohMask).nonzeroBitCount != 1 && i + gn < nc {
          let k = i + gn; gn += 1
          tgt = put(tgt, chP[k]); tRef = chT[k]; nMerged += 1
        }
        let lo = i, hi = i + gn
        i += gn
        var ns = 1
        stT[0] = tRef; stS[0] = tgt
        if gn > 1 {
          if g.lookup(cur, tgt) >= 0 { nGrouped += 1 } else {
            nFallback += 1
            ns = 0
            var mid = cur
            if g.hasOH {
              var tOh = -Double.infinity, minOh = Double.infinity, anyOh = false
              for k in lo..<hi where (g.ohMask >> chP[k]) & 1 == 1 {
                anyOh = true; tOh = max(tOh, chT[k]); minOh = min(minOh, chT[k])
              }
              for k in lo..<hi where (g.ohMask >> chP[k]) & 1 == 0 && (!anyOh || chT[k] < minOh) {
                mid = put(mid, chP[k]); stT[ns] = chT[k]; stS[ns] = mid; ns += 1
              }
              if anyOh {
                for k in lo..<hi where (g.ohMask >> chP[k]) & 1 == 1 { mid = put(mid, chP[k]) }
                stT[ns] = tOh; stS[ns] = mid; ns += 1
                for k in lo..<hi where (g.ohMask >> chP[k]) & 1 == 0 && chT[k] >= minOh {
                  mid = put(mid, chP[k])
                  let tp = chT[k]
                  stT[ns] = tp >= tOh ? max(tp, tOh) : tp; stS[ns] = mid; ns += 1
                }
              }
            } else {
              for k in lo..<hi { mid = put(mid, chP[k]); stT[ns] = chT[k]; stS[ns] = mid; ns += 1 }
            }
          }
        }
        for x in 0..<ns {
          let ts = stT[x], nxt = stS[x]
          if nxt == cur { continue }
          let k = g.lookup(cur, nxt)
          if k < 0 { throw missing("\(g.name): transition \(g.keyText(cur, nxt)) not in gate_table.yml") }
          cur = nxt
          nTrans += 1
          let (ei, es) = energyParts(g, k, li)
          e += ei + es
          addLeaf(li, IN, ei); addLeaf(li, SW, es)
          for y in g.swOff[k]..<g.swOff[k + 1] { let o = g.swF[y]; outT[o] = ts + delay(g, k, li, o) }
        }
      }
      eGates += e
      byCell[leafSym[li]] += e; cellTouched[leafSym[li]] = true
      let ob = lOutOff[li]
      for k in 0..<g.nout {
        let n = lOuts[ob + k]
        if v[n] != old[n] {
          if outT[k].isNaN {
            throw SimError(kind: "ModelTableMismatch", msg: "\(r.leaves[li].name) (\(g.name)): model switches output \(k), the gate table does not")
          }
          setT(n, outT[k])
        } else if !outT[k].isNaN { nGlitch += 1 }
      }
    }
  }

  func flopHalf(_ li: Int, _ h: Int) throws {
    let lf = r.leaves[li]
    let ft = r.flops[lf.type]
    let ins = lf.ins
    let q0 = q[li]
    let (qq, loaded) = flopQ(li, ft, prev: old, timed: true)
    q[li] = qq
    let el = ft.leak * per / 2 * 1e-6
    eLeak += el; addLeaf(li, LK, el)
    let ck = ft.ck >= 0 ? ins[ft.ck] : -1
    if ck >= 0 && inT(ck) && !ft.gated { eFlops += hv2 * ft.cClkb; addLeaf(li, CK, hv2 * ft.cClkb) }
    var tq: Double? = nil
    if loaded {
      let tc = tVal[ck]
      tq = tc
      let cap = t0 + tc
      let lim = t0 + (h == 0 ? 0.0 : per / 2) - per
      for (j, pi) in ft.data.enumerated() {
        let n = ins[pi]
        if last[n] > lim {
          let slack = cap + ft.setup[j][old[n] != 0 ? 0 : 1] - last[n]
          if setup[li] == nil || slack < setup[li]!.0 { setup[li] = (slack, period, j) }
        }
        if inT(n) {
          let hs = tVal[n] - (tc + ft.hold)
          if hold[li] == nil || hs < hold[li]!.0 { hold[li] = (hs, period, j) }
        }
      }
    }
    for pin in [ft.clr, ft.alEn] where pin >= 0 {
      let n = ins[pin]
      if v[n] != 0 && inT(n) { tq = tq == nil ? tVal[n] : max(tq!, tVal[n]) }
    }
    setFlopOuts(li, qq)
    if qq != q0 {
      guard let tq0 = tq else { throw missing("\(lf.name) (\(lf.sym)): Q changed with no clock, clear or load change in this half") }
      eFlops += hv2 * ft.cState + (ft.gated ? 2 * hv2 * ft.cClkb : 0.0)
      addLeaf(li, IN, hv2 * ft.cState)
      addLeaf(li, CK, ft.gated ? 2 * hv2 * ft.cClkb : 0.0)
      byCell[leafSym[li]] += hv2 * ft.cState; cellTouched[leafSym[li]] = true
      for (k, n) in lf.outs.enumerated() {
        guard let d = lf.tcq[k][v[n] != 0 ? 0 : 1] else { throw missing("\(lf.name) (\(lf.sym)): no clock-to-Q for output \(k)") }
        setT(n, tq0 + d)
        eFlopNets += hv2 * load[n]
        addLeaf(li, SW, hv2 * load[n])
      }
    }
  }

  func endHalf(_ key: Int) {
    for n in tList { last[n] = t0 + tVal[n] }
    if key >= 0 {
      let e = r.sta[key][0], l = r.sta[key][1]
      for n in tList {
        let tv = tVal[n]
        guard let ee = e[n], let ll = l[n] else { outside += 1; continue }
        if !(ee - 1e-9 <= tv && tv <= ll + 1e-9) { outside += 1 }
      }
    }
    swap(&v, &old)
  }

  // values after half B are in old (endHalf swapped them)
  func f3Row() {
    var row: [String] = []
    for x in r.f3 {
      let w = x.nets.count
      var s = ""
      var k = ((w + 3) / 4) * 4 - 4
      while k >= 0 {
        var nib = 0
        for b in 0..<4 where k + b < w { nib |= Int(old[x.nets[k + b]]) << b }
        s.append(String(nib, radix: 16))
        k -= 4
      }
      row.append(s.isEmpty ? "0" : s)
    }
    f3.append(row)
  }

  func run() throws {
    for (k, p) in r.periods.enumerated() {
      if k == 0 {
        try powerUp(p.b); f3Row()
        if rec { chInit = (0..<nNets).map { old[$0] } }
        continue
      }
      period += 1
      t0 = Double(period) * per
      try half(p.a, p.t, 0)
      if rec { for n in tList { chEv.append((k, 0, n, tVal[n])) } }
      for (j, n) in r.outputs.enumerated() { outTA[j] = inT(n) ? tVal[n] : .nan }
      endHalf(p.sa)
      try half(p.b, p.t, 1)
      if rec { for n in tList { chEv.append((k, 1, n, tVal[n])) } }
      var mx = Double.nan
      for (j, n) in r.outputs.enumerated() {
        let tt = inT(n) ? tVal[n] : outTA[j]
        if tt.isNaN { continue }
        if tt > late[j].0 { late[j] = (tt, k) }
        if mx.isNaN || tt > mx { mx = tt }
      }
      tRows.append(mx)
      endHalf(p.sb)
      f3Row()
    }
  }
}

// ---- result, written by hand: Swift's Double description is the shortest round-trip text, as Python's repr ----
func num(_ x: Double) -> String { x.isNaN ? "NaN" : x.isInfinite ? (x > 0 ? "Infinity" : "-Infinity") : "\(x)" }
func str(_ s: String) -> String {
  let d = try! JSONSerialization.data(withJSONObject: [s], options: [.fragmentsAllowed])
  let t = String(decoding: d, as: UTF8.self)
  return String(t.dropFirst().dropLast())
}

let args = CommandLine.arguments
guard args.count == 3 || (args.count == 5 && args[3] == "--changes") else {
  print("usage: ArchTime REQUEST.json RESULT.json [--changes CHANGES.json]"); exit(2)
}
do {
  let req = try JSONDecoder().decode(Req.self, from: try Data(contentsOf: URL(fileURLWithPath: args[1])))
  let sim = try Sim(req)
  sim.rec = args.count == 5
  let t0 = Date()
  try sim.run()
  let secs = Date().timeIntervalSince(t0)
  var o = "{\"seconds\": \(num(secs)), \"outside\": \(sim.outside),\n"
  o += "\"e\": {\"inputs\": \(num(sim.eInputs)), \"gates\": \(num(sim.eGates)), \"flops\": \(num(sim.eFlops)), "
  o += "\"flop_nets\": \(num(sim.eFlopNets)), \"leakage\": \(num(sim.eLeak))},\n"
  o += "\"n\": {\"transitions\": \(sim.nTrans), \"grouped\": \(sim.nGrouped), \"fallback\": \(sim.nFallback), "
  o += "\"glitches\": \(sim.nGlitch), \"onehot_held\": \(sim.nHeld), \"onehot_merged\": \(sim.nMerged)},\n"
  o += "\"byCell\": {" + sim.syms.indices.filter { sim.cellTouched[$0] }
    .map { "\(str(sim.syms[$0])): \(num(sim.byCell[$0]))" }.joined(separator: ", ") + "},\n"
  o += "\"leaf\": [" + (0...sim.nLeaves).filter { sim.leafTouched[$0] }.map { i in
    "[\(i == sim.nLeaves ? -1 : i), [" + (0..<4).map { num(sim.leafE[4 * i + $0]) }.joined(separator: ", ") + "]]"
  }.joined(separator: ",\n") + "],\n"
  for (name, recs) in [("setup", sim.setup), ("hold", sim.hold)] {
    o += "\"\(name)\": [" + recs.indices.compactMap { i in
      recs[i].map { "[\(i), \(num($0.0)), \($0.1), \($0.2)]" } }.joined(separator: ", ") + "],\n"
  }
  o += "\"late\": [" + req.outputs.indices.map { j in
    "[\(req.outputs[j]), \(num(sim.late[j].0)), \(sim.late[j].1)]" }.joined(separator: ", ") + "],\n"
  o += "\"tRows\": [" + sim.tRows.map(num).joined(separator: ", ") + "],\n"
  o += "\"f3\": [" + sim.f3.map { "[" + $0.map { "\"\($0)\"" }.joined(separator: ", ") + "]" }.joined(separator: ",\n") + "]}\n"
  try o.write(toFile: args[2], atomically: true, encoding: .utf8)
  if sim.rec {
    let nm = req.netNames.map(str)
    var c = "{\"per\": \(num(req.per)), \"init\": {"
    c += nm.indices.map { "\(nm[$0]): \(sim.chInit[$0])" }.joined(separator: ", ") + "},\n\"events\": ["
    c += sim.chEv.map { "[\($0.0), \($0.1), \(nm[$0.2]), \(num($0.3))]" }.joined(separator: ",\n") + "]}\n"
    try c.write(toFile: args[4], atomically: true, encoding: .utf8)
  }
} catch let e as SimError {
  print("\(e.kind): \(e.msg)"); exit(1)
} catch {
  print("ArchTime: \(error)"); exit(1)
}
