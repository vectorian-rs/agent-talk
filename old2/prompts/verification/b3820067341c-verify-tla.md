# Independently verify a TLA+ specification

Use a fresh session and a separate checkout. Do not accept the author's reasoning, verdict or run logs as evidence. Do not repair the candidate or production code, approve a release, or deploy.

## Inputs

Require the task scope, original contract and acceptance criteria, pinned implementation revision, candidate Git tree ID and checkout reference, allowed artifact paths, approved checker and commands, and a separate evidence directory. Check that the implementation revision is available and the clean candidate checkout matches the supplied tree ID before running any checks. Verify that only allowed artifact paths changed from the implementation revision. Keep verifier logs, scratch files and challenge variants outside the frozen tree. Confirm the checkout is still clean and has the same tree ID at the end.

## Review and reproduce

1. Inspect the contract and code at the pinned implementation revision **before opening the model or author challenges**. Independently write down the expected transitions, properties, and failure cases. Cite paths and symbols that establish synchronization, atomic boundaries, scheduling and recovery behavior. For Rust, inspect actual locks, await points and runtime behavior; do not infer them from model action names. Separate contract requirements from code behavior.
2. Read the frozen model and configs. Compare their action boundaries and assumptions to the independently reconstructed behavior. Reject stale PlusCal translations or competing authoritative representations. Look for invariants that restate guards, unreachable antecedents, missing intermediate states, premature replay, and bounds that eliminate relevant concurrency. Check intended completion, deadlocks, fairness and any temporal properties in scope. Identify where the abstraction could hide an implementation discrepancy.
3. Independently rerun the baseline, author mutations and reachability witnesses using the pinned checker. Inspect traces against the intended property or target state. A parse error, unrelated deadlock or incomplete search is not a successful challenge. Check that bounds, selected properties, fairness and exploration status support the claimed result.
4. Add at least one new adversarial challenge not supplied by the author. In scratch space, introduce a plausible fault (e.g. move a barrier guard across an action boundary), vary a discriminating bound, or force a missing schedule. State the expected outcome first and execute it. A surviving deliberate fault needs an explanation or a stronger model/property. A larger bound that cannot finish is inconclusive, not a pass. Independently assess code conformance using the traced implementation and relevant existing checks where available; do not infer it from TLC.

## Report

Return exactly one verdict, followed by evidence, scope, limitations and the next action:

| Verdict | Use when |
|---|---|
| PASS | Complete bounded checks, meaningful challenges and implementation evidence support the contract in scope. |
| REVISE | The model, abstraction, properties or coverage need correction. Name the missing scenario or check. |
| IMPLEMENTATION_GAP | Implementation evidence demonstrates a contract discrepancy. Cite the requirement, code and observed or traceable sequence. Report separately from model findings. |
| BLOCKED | Required inputs, tooling or evidence are missing, or a required run cannot be completed. |
| NOT_APPLICABLE | A different verification method better addresses the task. Name it and explain why. |

Include the implementation revision and candidate tree ID, checker version, exact commands/configs, selected properties, bounds, state counts, exit and completion status, and trace and evidence locations. Include the independent challenge and its outcome. A PASS is not a proof of arbitrary production executions.
