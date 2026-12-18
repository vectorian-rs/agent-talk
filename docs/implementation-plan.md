# Server MVP implementation plan

[PR #44](https://github.com/vectorian-rs/agent-talk/pull/44) brought steps 1–4 to `main`. See the [specification](mvp-spec.md) and [implementation review](mvp-verification.md) for outstanding acceptance checks.
Build the read-only dashboard before retaining private evidence. Use one fresh session and one reviewed pull request per row.

| Order | Implementation prompt | Result to verify |
|---|---|---|
| 1 | [Authenticated API and project configuration](implementation/01-api.md) | Reject unauthorized requests and invalid project settings before any side effect. |
| 2a | [Server execution and lightweight CLI](implementation/02-execution.md) | Close the CLI while a registered command runs. Retrieve its result by ID. |
| 2b | [Project discovery and plans](implementation/02-execution.md) | Activate reviewed definitions and recover status after restart. |
| 2c | [Governed task submission](implementation/02-execution.md) | Check review pins, authority and handoff before running one task. |
| 3 | [Streams and lifecycle](implementation/03-streams.md) | Supervise Pi, bound both streams and recover from interruption without a second launch. |
| 4 | [OpenTelemetry and Honeycomb](implementation/04-telemetry.md) | Inspect sanitized traces locally. Preserve execution when export fails. |
| 5a | [Dashboard foundation](implementation/05a-dashboard.md) | Inspect active work, group totals and filtered attempt history without JavaScript. |
| 5a.1 | [Reliable submission](implementation/05a1-submission.md) | Recover an uncertain submission by request ID. Keep the hub responsive during preparation. |
| 5a.2 | [Accurate telemetry](implementation/05a2-telemetry.md) | Check for duplicate POSTs and distinguish zero cost from missing cost. |
| 5b | [Browser access and details](implementation/05b-details.md) | Authenticate before opening project progress or an attempt timeline. |
| 5c | [Local artifact retention](implementation/05c-retention.md) | Inspect an approved answer, change and check evidence after restart. Enforce expiry. |
| 5d | [Verification and comparisons](implementation/05d-verification.md) | Prevent incomplete handoffs. Bind AUTH-4 to explicitly verified AUTH-1 and AUTH-3 results. |
| 5e | [Offline GEPA evidence](implementation/05-evidence.md) | Reconstruct an approved, scored training example without an external service. |
| 6 | [Acceptance and release gates](mvp-verification.md#release-gates) | Recheck all scenarios, publish measurements and list open gates. No automatic release. |

See the [UI stack decision and page map](implementation/05a-dashboard.md#stack-decision) before changing any browser route.

## After the server MVP

These plans measure delivery, not server acceptance. They add no MVP release gates. Use the same session rules for implementation. Start with synthetic cases. Each live trial requires separate approval.

| Order | Plan | Result to verify |
|---|---|---|
| 7 | [Controlled comparisons](implementation/07-comparisons.md) | Compare matched work across configurations. Include failed attempts, review and correction. |
| 8 | [Optimization experiments](implementation/08-optimization.md) | Test one change on unseen work. Record regressions, time, cost and the owner’s decision. |

## Start a session

Use a clean checkout of `vectorian-rs/agent-talk`. Record the approved main commit after the preceding merge.
Give the session this instruction. Replace the path and revision for each row.

~~~text
Read docs/implementation/01-api.md and implement only that prompt.
Expected main revision: <full commit SHA>.
~~~

## Session rules

1. Read applicable repository instructions and the [specification](mvp-spec.md). Check the expected revision, clean worktree and prerequisite behavior.
   Stop on a mismatch. Branch from the approved main revision. Use no prior conversation, database, test state or parallel agents.
2. Write a failing regression test first. Implement the smallest complete change through the real caller in the existing Mix project.
   Use synthetic fixtures, temporary SQLite storage and loopback services. Never use live credentials, providers or deployments.
3. Run [baseline checks](mvp-verification.md#baseline-checks), the prompt checks and `git diff --check`. Keep existing protections and unrelated tests.
   Update current instructions and the [findings](mvp-verification.md#findings). Link passing tests and identify remaining gaps per scenario.
4. Return the base revision, changed files, test results, open gates and next prerequisite. Include the commit and PR if authorized.
   Stop for owner review. Never merge, start the next session or retry automatically.

## Completion

The owner starts each next session after reviewing and merging the previous change. Use a fresh session for any retry.
Require all [acceptance scenarios](mvp-spec.md#acceptance-scenarios) and [release gates](mvp-verification.md#release-gates) before releasing the MVP.
Keep live trials separate. Obtain explicit provider, model and budget approval first.
