# Review code simplicity

## Scope

Follow repository instructions and the requested range, paths, and focus. Inspect the full diff, not summaries:

- PR: resolve base and head.
- Current branch: compare HEAD to its merge base with the PR base or default branch. Include staged, unstaged, and relevant untracked files.

Read callers and tests. Investigate attribute changes and unexplained differences. Check generator inputs and compare regenerated files with tracked outputs.

## Four passes

When supported and permitted, assign each pass to a separate read-only reviewer with the same diff, scope, instructions, and focus. Run concurrently within host limits. Otherwise run sequentially and report self-review, not independent review.

1. **Reuse.** Search beyond the diff for logic or data sources with matching contracts.
2. **Clarity.** What must readers track at once? Question redundant state, copied blocks, excess parameters, nesting, and strings replacing existing types.
3. **Efficiency.** Trace execution before flagging repeated work, copies, I/O, broad reads, missed safe concurrency, or unbounded retention.
4. **Design.** Does this layer own the decision? Remove duplicated policy, competing sources of truth, and needless abstractions without erasing useful boundaries.

For each finding, name the location, concrete cost, and smallest useful change. None is a valid result.

## Runtime checks

Account for every changed file, including build scripts, fixtures and generated inputs. Trace each execution path through its callers. For each new or retained executable, interpreter, native binding or dependency on that path:

- State the capability needed, the simpler built-in or existing alternatives checked and the evidence they fall short. Separate build, test and runtime requirements. Flag hidden dependencies, hardcoded executable paths and embedded scripts.
- Verify literal arguments, working directory, environment, input ownership and output limits. Test invalid executable formats for implicit shell fallback. Check supervisor failure, exit status and deadlines with both continuous output and a stalled reader. A source scan cannot establish behavior.
- Trace cancellation and owner loss through cleanup. Check process identity across PID reuse, surviving group members and denied signals on each supported platform.
- Check the smallest documented protocol needed. Change a valid definition or configuration between display and approval. Require rejection without side effects, then a successful fresh approval. Compare actual user actions, stored results and rendered values, including unavailable versus zero.

Report unsupported assumptions and untested platforms. Do not pass an unjustified dependency, ignored failure or missing critical check on the strength of a green suite.

## Resolve and verify

Check each finding against the code and remove duplicates. Propose behavior changes separately.

Report findings only unless the task explicitly authorizes simplification edits. If authorized, make the edits yourself in a matching checkout or isolated worktree. Preserve unrelated work, public interfaces, outputs, errors, source spans, encodings, evaluation order, resource limits, and work accounting. Never weaken tests or add dependencies.

After each fix, run relevant checks and repeat affected passes until resolved or blocked.

Report comparison, scope gaps, final commit, uncommitted changes reviewed or made, reviewer mode, fixes, unresolved findings with reasons, and checks run. Distinguish local edits from the PR head. If already clear, say no simplification was needed.
