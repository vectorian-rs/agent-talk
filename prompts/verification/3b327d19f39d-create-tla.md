# Create a TLA+ specification

Author a bounded model of one feature or protocol. Work in a dedicated checkout. Change only the approved model, checker configuration and verification artifacts. Do not repair the implementation or deploy.

## Inputs

Require a task scope, pinned implementation revision and checkout, documented contract and acceptance criteria, allowed edit paths, approved checker and commands, and an evidence directory outside the candidate tree. Check the revision and start from a clean checkout. For a corrective round, take the previous candidate and actionable findings. If required inputs or tooling are missing, report BLOCKED. If action ordering, concurrency, retries or recovery are not material and executable tests would answer the question better, report NOT_APPLICABLE and name the alternative.

## Model and check

1. Read the contract and implementation before any existing model. Trace actual entry points, synchronization and ownership, atomic boundaries, and failure paths. Distinguish requirements from observed behavior. Cite revision, paths and symbols. For Rust, inspect actual lock lifetimes, await points and task scheduling where relevant. Report discrepancies rather than weakening the contract to match the code.
2. Keep one authoritative representation: write direct TLA+, or use PlusCal as source and regenerate and check its translation with the pinned translator. Do not hand-maintain both. Define actors, state, initial conditions, actions, finite bounds and abstractions. Map actions and properties back to the contract and implementation. Split actions at observable or interleavable boundaries, such as a flush barrier or replay eligibility change. Choose bounds that allow competing actors and do not mask snapshot, capacity or scheduling defects.
3. Derive safety invariants independently of action guards. Check intermediate as well as final states. Model successful termination explicitly; keep deadlock checking enabled where supported and distinguish unexpected deadlock from completion. If progress is in scope, state the temporal properties and fairness assumptions and check them separately. Explain any unmodeled obligations.
4. Run the project's pinned checker and configs (e.g. TLC via an approved task). Require complete exploration for each claimed bounded result. For each critical safeguard in scope, isolate a deliberate fault, such as removing a flush guard or enabling replay too early. Require a trace violating the expected property, not merely a parse error, timeout, unrelated deadlock or state-limit hit. Keep mutations out of the baseline. Demonstrate meaningful scenarios with replayable reachability witnesses, e.g. a separate configuration whose deliberately false-at-target invariant yields a trace to that target. Inspect each trace; a passing baseline alone is not reachability evidence.

## Deliver

Record the checker and translator versions, exact commands and configs, bounds, enabled properties, state counts, completion status, traces, and how to reproduce the baseline, mutations and witnesses. Separate bounded model evidence from implementation conformance evidence; neither proves arbitrary execution. Report incomplete or unsupported checks and any implementation discrepancies.

List the candidate paths and the evidence location. The task owner freezes all candidate files, including new ones, and records the implementation revision, candidate Git tree ID and a reference the verifier can check out. Keep private reasoning, conclusions, run logs and annotated traces outside the handoff. Supply neutral reproduction instructions and locate any author challenges so the verifier can avoid duplicating them after reconstructing the contract.
