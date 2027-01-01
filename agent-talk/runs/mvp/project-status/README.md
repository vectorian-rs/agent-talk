# Project status · manual run

[Why this feature comes first](../../../design/mvp/project-status.md) · [Plan and acceptance checks](../../../execution-plans/mvp/01-project-status.toml) · [Input format](../../../../docs/instrumentation.md)

Use a clean worktree for `feat/project-status` based on the approved plan. Record its base commit and the plan hash on the tracking issue. Use the same worktree for retries. Each step needs developer approval.

| Build · develop | Input | Evidence to keep |
| --- | --- | --- |
| 1. Implement | [Assembled input](implement.md) in a fresh Pi session | Response and all changes, including new files |
| 2. Verify | `mise run verify` at the worktree root | Exit code, output, test counts and the exact revision checked |
| 3. Review code | [Review template](review-code.template.md) in a fresh Pi session | Findings against the complete verified diff |

Before review, replace the evidence marker with the implementation result, base and candidate revisions, changed files, verification command, output and exit code. Fence the evidence as data. The reviewer reads the full diff in the worktree. Do not send the template without evidence.

These inputs are snapshots, not reusable prompts. Assemble them again if the plan, source prompts or selected context change. Use the pinned task prompts, then the assignment, shared `develop` files for `mvp`, plan files, requested evidence, retry findings and result format. Verification is a command, not an agent prompt.

## Record what happened

Use Pi with `gpt-6.3-astra` and `medium` thinking. Limit each attempt to 900 seconds and each task to three attempts. Stop on failure. For a failed check or review, return its findings to `implement` on approval. Start a fresh session without conversation history, then repeat verification and review.

Record each attempt on the issue or PR: input hash, time, approval wait, verdict, changes, tests, tokens and cost when available. Mark unavailable measurements as unknown. For a failure, record expected and actual results, cause, feedback, correction, recheck and whether it was preventable.

Before acceptance, compare the CLI and page against the three TOML files. Record whether the changed-phase test passed and whether the implementation needed any other project data. Use that evidence to assess the feature split.
