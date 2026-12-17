# Server MVP implementation plan

[PR #27](https://github.com/vectorian-rs/agent-talk/pull/27) delivers the client baseline, [specification](mvp-spec.md), [baseline review](mvp-verification.md) and these five prompts.
Implement the server in order after that merge. Use one fresh session and one pull request per row by default. For the owner-requested review stack, branch each change from its tested predecessor. Review and merge separately in order.

| Order | Implementation prompt | Result to verify |
|---|---|---|
| 1 | [Authenticated API and project configuration](implementation/01-api.md) | Reject unauthorized requests and invalid project settings before any side effect. |
| 2a | [Server execution and lightweight CLI](implementation/02-execution.md) | Close the CLI while a registered command runs. Retrieve its result by ID. |
| 2b | [Project discovery and plans](implementation/02-execution.md) | Activate reviewed definitions and recover status after restart. |
| 2c | [Governed task submission](implementation/02-execution.md) | Check review pins, authority and handoff before running one task. |
| 3 | [Streams and lifecycle](implementation/03-streams.md) | Supervise Pi, bound both streams and recover from interruption without a second launch. |
| 4 | [OpenTelemetry and Honeycomb](implementation/04-telemetry.md) | Inspect sanitized traces locally. Preserve execution when export fails. |
| 5 | [GEPA evidence](implementation/05-evidence.md) | Recover an approved evaluation example offline. Check permissions, scoring and expiry. |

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
Require all [seven scenarios](mvp-spec.md#acceptance-scenarios) and [release gates](mvp-verification.md#release-gates) before releasing the MVP.
Keep live trials separate. Obtain explicit provider, model and budget approval first.
