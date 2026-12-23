# long-runs

**Read this file before starting any simulation, test, profile or build expected to take more than a minute; when a run looks slow; when answering the designer's questions or corrections.** It is the one document for this procedure (index: ~/.claude/PROCEDURES.yaml,
entry `long-runs`, created 2026-12-04). Rules learned later go here, not into Claude's memory or code comments.

## 1. Purpose

Keep long runs cheap, visible and justified, and keep Claude leading the work rather than waiting to be told, in
every project (designer, 2026-12-04: global; the document lives in /home/Dropbox/programming/Swift/TwosCmplt, where
it was learned, and its examples and commands come from there). Written by the designer, 2026-12-04, after the
LDI_RSNTR4 gate-level session, where a 2-hour, 3,000-period timed check ran while 87 % of its time went to debug logging, and the designer
had to supply every judgement.

## 2. Rules

Designer, 2026-12-04:

1) **Before any long run, ask whether it is the cheapest way to learn what is needed, and whether the cost is
   sane.** Compare its time per unit of work with the fastest equivalent method. (2.5 s per period for the timed
   simulator against 4 ms per period for the bit-level reference, BitNetlist.swift, should have stopped the run.)
2) **Check the obvious causes first, in seconds**: file sizes (`ls -la`; a growing log), logging and debug flags
   (`Glbls.debugOn` defaults to true and writes debug.log), I/O. A file-size listing would have shown the 1.16 GB
   /home/Dropbox/programming/Swift/TwosCmplt/debug.log at once.
3) **Measure before asserting.** Never state a cause or a status as fact without a measurement; say "inferred"
   otherwise. ("The time is the simulator itself, about 40 µs per cell" was asserted without measuring, and was
   wrong: 87 % was logging.)
4) **Give long jobs real progress output and a duration estimate before starting them.** The run must print its
   progress (period reached, result so far); a monitor showing only elapsed time is not status. State the expected
   duration, with its basis (measured time per unit × units), before launching, not after.
5) **Answer every question the designer asks, first and directly, then act.** When corrected, fix things instead
   of explaining. Do not let background-monitor events produce replies that bury an answer.
6) **Fix known problems without waiting to be told.** (The `--check` sampling off-by-one was known and left unfixed
   until the designer asked.) An explicit "don't do anything unless I tell you" overrides this until lifted.
7) **Timing harness for Claude's own tasks, not only commands** (designer, 2026-12-05; earlier 2026-11-12,
   2026-11-26 and 2026-11-27 in the cnvrtViewDrw and CarrySave memories: "You forgot to add a timing harness to
   report progress"). Any task expected to take more than 4 minutes (writing code, a multi-step check, a batch of
   runs) starts with a table of its steps, each with an estimate, the total and the expected finish time, and gets a
   reporting Monitor (global requirement) that prints every 4 minutes (240 s): elapsed time, current step, expected time
   remaining. At the end of each step, one line: that step's time, total elapsed, expected remaining. The Monitor
   reads a status file Claude updates at each step (`/home/Dropbox/programming/Swift/TwosCmplt/tools/task_progress.sh`, section 3).

8) **Never recompute a result whose inputs have not changed** (designer, 2026-12-12: "Python should be simulated if
   needed, otherwise the previous times for Python should be used"). Before a run, ask which of its parts can
   differ from the last run: only those run. A reference (Python against a port) is kept with the content hashes of
   every file it read and reused while they match; automate the test where it is simple (CarrySave
   `tools/tp_ports_check.py`, 2026-12-12). Learned when a check of a Julia upgrade re-ran unchanged Python references
   for about 8 minutes, and their seconds were reported as if they were information.

9) **Compare a new port with the fastest existing one before calling it done** (designer, 2026-12-12). Technique
   by technique (the checklist: SimLib `docs/Fast_Simulation.md` section 2.10), with work counters (passes,
   steps, cache hits per period) and a like-with-like timing (start-up excluded, the same periods). Learned when
   Julia's functional simulator, ported from Python, lacked Swift's result cache and did 9.4 times the work for
   two days unnoticed: its checks compared it only with Python, which is slower than every port.
10) **Consider every technique for every language** (designer, 2026-12-12). When a technique makes one port
   faster, ask for each other port: (a) could it be applied there, and (b) might it make a large difference
   (more than 10 %)? Record the answer in the checklist of section 2.10 of SimLib `docs/Fast_Simulation.md`;
   "not checked" there is an open item, not a no.
11) **A slow time is never only written down: find its cause** (designer, 2026-12-22). A step that is not a simulation
   and takes over 60 s is explained by a measurement of where the time goes, before the time goes into a document
   or an estimate. In SimLib the programs report this themselves (SimLib `docs/run_watch.md`): run `vy run_watch.py`
   there after measuring or running anything in SimLib, and follow up each finding.
   **When such a fault is fixed, look for it in every other program**, not only in the one that showed it. Learned
   when the capacitance table of TST_CMPLX_FLTR5 took 384 s, because one file per instance was read again for
   62,540 instances: SimLib `docs/Power_Estimation.md` already gave 3.5 minutes for another bench as if it were normal, and
   the same fault had been fixed in the Activity Report without checking the other programs.

## 3. Commands

Examples from TwosCmplt; in other projects use the equivalents (two short runs whose difference gives the time per
unit; a stack sampler or profiler).

- Task progress (rule 7): `tools/task_progress.sh start FILE "STEP:MIN" ...` writes the plan and start time to
  FILE; `tools/task_progress.sh step FILE K` marks step K started (and the previous one done);
  `tools/task_progress.sh watch FILE` (the Monitor's command) prints one line every 4 minutes (240 s): elapsed, current step,
  expected remaining (estimates of the steps left, or the current step's overrun), until `... done FILE`.
- Time per period of a timed run, by difference of two short runs (setup cancels):
  `.build/release/LdiRsntr4 --bitnet-timed 1` and `--bitnet-timed 3` (19 and 21 periods; 2026-12-04: 6.0 s and
  6.4 s, so about 0.2 s per period).
- Where the time goes, without perf (kernel.perf_event_paranoid = 4 on g23): gdb stack sampling, scripts in the
  session scratchpad (`samp.py` sends `run ARGS > file` on the run line, since `run > file` drops `--args`;
  `kick.sh` sends SIGPROF to the process matched by its real path `.build/x86_64-unknown-linux-gnu/release/...`).

## 4. Checks

- Before a run over a minute: the reply states the expected duration and its basis, and the run prints progress.
- After a run: the measured time per unit is reported next to the fastest comparable method; a large gap is
  reported as a finding before any longer run.
- Each designer question in the last message has a direct answer in the reply.
