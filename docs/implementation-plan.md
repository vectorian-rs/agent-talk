# Server MVP implementation plan

[PR #44](https://github.com/vectorian-rs/agent-talk/pull/44) brought steps 1–4 to `main`. [PR #51](https://github.com/vectorian-rs/agent-talk/pull/51) completed integration through 5d. See the [specification](mvp-spec.md) and [implementation review](mvp-verification.md) for outstanding acceptance checks.

## Proposed path to a usable MVP

The first demonstration should take one real requirement from a Git repository to an independently reviewed revision. [Follow the workflow](delivery.svg). These are proposed product increments, not steps imposed on every project. Deliver one change at a time against the latest merged main branch.

| Order | What the operator can do | How to demonstrate it |
|---|---|---|
| 1. Projects | Choose a registered repository and see its specification, plan and progress. | Explain an empty plan or a blocked task without opening SQLite. |
| 2. Specification and planning | Refine observable requirements, inspect the repository and agree on decisions before execution. | Trace every scenario to a task, its inputs, expected output, domain review and independent check. Save Markdown and v1 JSON in Git. |
| 3. Execution | Preview one approved task, start it explicitly, monitor or cancel it. | Reject stale inputs. Run only the chosen task in a fresh session. Show exit separately from review. |
| 4. Artifacts | Inspect the actual diff, retrieve a patch and integrate it explicitly. | Apply a reviewed change in a clean checkout. Show what was not retained. Never silently modify the owner's checkout. |
| 5. Review | Request a change or pass one result, then review the whole revision against the specification. | Show a passing task and a failing integrated scenario. Fix it and review the new revision. Preserve prior decisions. |
| 6. Acceptance | Deliver a small feature end to end. | Repeat with deterministic fixtures, then one separately approved Pi trial. Hand the passing revision to the owner. Stop before deployment unless separately authorized. |

**Today:** the CLI controls execution. Browser access covers public summaries and private result review. Before adding private project views, authoring, execution or cancellation, revise [R4](mvp-spec.md#r4-inspect-work-and-review-results) and test each permission separately. Keep release authority outside the browser.

The demonstration does not replace the [release gates](mvp-verification.md#release-gates). Keep controlled comparisons and prompt optimization out of the demonstration. Offline evaluation evidence remains a separate server requirement.

## Server milestones

First usable review: submit one approved task with the CLI, open [private review](hub.md#review-in-the-browser), inspect the answer and changed files, run independent checks and record a decision. No comparison, scoring or optimization infrastructure is needed for this trial.

| Order | Implementation prompt | Result to verify |
|---|---|---|
| 1 | [Authenticated API and project configuration](implementation/01-api.md) | Reject unauthorized requests and invalid project settings before any side effect. |
| 2a | [Server execution and lightweight CLI](implementation/02-execution.md) | Close the CLI while a registered command runs. Retrieve its result by ID. |
| 2b | [Project discovery and plans](implementation/02-execution.md) | Activate reviewed definitions and recover status after restart. |
| 2c | [Governed task submission](implementation/02-execution.md) | Check review pins, authority and handoff before running one task. |
| 3 | [Streams and lifecycle](implementation/03-streams.md) | Supervise Pi, bound both streams and recover from interruption without a second launch. |
| 4 | [OpenTelemetry and Honeycomb](implementation/04-telemetry.md) | Inspect sanitized traces locally. Preserve execution when export fails. |
| 5a | [Dashboard foundation](implementation/05a-dashboard.md) | Inspect active work, group totals and filtered attempt history without JavaScript. |
| 5b | [Browser review](implementation/05b-details.md) | Sign in and review one attempt without exposing the API credential. |
| 5c | [Local artifact retention](implementation/05c-retention.md) | Inspect an approved answer, change and check evidence after restart. Enforce expiry. |
| 5d | [Verification](implementation/05d-verification.md) | Record one independent decision. Preserve existing prerequisite checks. |
| 5e (later) | [Offline GEPA evidence](implementation/05-evidence.md) | Reconstruct an approved, scored training example without an external service. |
| 6 | [Acceptance and release gates](mvp-verification.md#release-gates) | Recheck all scenarios, publish measurements and list open gates. No automatic release. |

The [telemetry correction](implementation/05a2-telemetry.md) is independent of browser and retention work. Submission recovery is deferred. A timeout does not mean rejection; reuse the identical request and request ID.

See the [UI stack decision and page map](implementation/05a-dashboard.md#stack-decision) before changing any browser route.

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
