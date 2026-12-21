# Agent Talk MVP roadmap

**Plan thoroughly. Build incrementally. Verify independently. Deploy explicitly.** The first demonstration delivers one real feature from a request to an independently reviewed Git revision. [See the workflow](delivery.svg).

## Product roadmap

These IDs track product changes, not task categories or GitHub numbers. Scores are estimates out of 10, not progress or [design review scores](design.md#repeat-the-design-review).

| ID | Feature | Simplicity | Customer value | Demonstration |
|---|---|---:|---:|---|
| P1 [#54](https://github.com/vectorian-rs/agent-talk/pull/54) | Projects and navigation | 9 | 10 | Select a project. Explain its requirements, decisions, progress and blockers. |
| P2 [#55](https://github.com/vectorian-rs/agent-talk/pull/55) | Specification creation, refinement and planning | 7 | 10 | Review the specification, ordered plan and individual tasks in the UI before export and after activation. Trace each scenario to its tasks and checks. |
| P3 [#56](https://github.com/vectorian-rs/agent-talk/pull/56) | Task preview, execution, monitoring and cancellation | 7 | 10 | Preview without launching. Reject stale inputs. Start or cancel one authorized attempt explicitly. |
| P4 | Artifact inspection, Git patches and integration | 8 | 10 | Inspect retained changes and omissions. Apply a reviewed patch in a clean checkout. Pin the integrated revision. |
| P5 | Task and specification reviews | 8 | 10 | Review one result (UPDATE/PASS), then the integrated revision (PASS/FAIL). Show a passing task and a failing scenario. Preserve prior decisions. |
| P6 | End-to-end acceptance with a real feature | 8 | 10 | Use Agent Talk to build [prompt execution history](implementation/p2-planning-workspace.md#worked-example-prompt-execution-history). Start with fixtures. Run a Pi trial only with separate approval. Stop at a reviewed revision. |

See the [current implementation](mvp-verification.md), [local browser workflow](mvp-spec.md#r4-inspect-work-and-review-results) and [page map](implementation/05a-dashboard.md#page-map). The demonstration does not replace the [release gates](mvp-verification.md#release-gates). Defer comparisons and prompt optimization. Offline evaluation evidence remains a separate server requirement.

## Parallel development

P1 is available through [local browsing](hub.md#browse-projects-locally). P2 and P3 can develop independently from `main` in isolated sessions. Each PR targets `main` directly. Do not build on another agent's branch. This is a development arrangement, not concurrent hub execution.

| Agent | Owns during parallel work | Independent fixture |
|---|---|---|
| P1 | Project pages, navigation and shared browser request checks | Two registered projects, one without an active plan |
| P2 | Planning forms, draft validation and export | A request and pinned repository, no active plan |
| P3 | Task preview, attempt status and explicit controls | An owner-activated plan and a synthetic command |

Use the [P1 integration contract](implementation/p1-project-navigation.md#integration) for shared routing and layout. Follow the [single-operator design](design.md#one-operator-one-laptop). Do not build login, sessions or project grants for P2 or P3. Test each feature against the loopback server.

Use the [page map](implementation/05a-dashboard.md#page-map) as the handoff. Each feature accepts a Plug request and returns a response. The server checks the action and supplies the project from registration, never from form data. P2 exports Git files, not execution state. P3 reads only an activated plan, never P2 drafts.

**Integrate one at a time.** Review the documentation and workflow first. Update each remaining branch from the latest merged `main`, connect only its own routes and rerun the real browser and CLI checks before requesting merge. Handler tests alone are not acceptance. P3 does not require P2 to create a plan.

## Server milestones

These record implementation history, including earlier authentication work. They are not the product roadmap above. [#44](https://github.com/vectorian-rs/agent-talk/pull/44) integrated steps 1–4 and [#51](https://github.com/vectorian-rs/agent-talk/pull/51) completed integration through 5d. Step 5e is deferred. Step 6 remains open.

| Order | Implementation prompt | Result to verify |
|---|---|---|
| 1 | [Authenticated API and project configuration](implementation/01-api.md) | Reject unauthorized requests and invalid project settings before any side effect. |
| 2a | [Server execution and lightweight CLI](implementation/02-execution.md) | Close the CLI while a registered command runs. Retrieve its result by ID. |
| 2b | [Project discovery and plans](implementation/02-execution.md) | Activate reviewed definitions and recover status after restart. |
| 2c | [Governed task submission](implementation/02-execution.md) | Check review pins, authority and handoff before running one task. |
| 3 | [Streams and lifecycle](implementation/03-streams.md) | Supervise Pi, bound both streams and recover from interruption without a second launch. |
| 4 | [OpenTelemetry and Honeycomb](implementation/04-telemetry.md) | Inspect sanitized traces locally. Preserve execution when export fails. |
| 5a | [Dashboard foundation](implementation/05a-dashboard.md) | Inspect active work, group totals and filtered attempt history without JavaScript. |
| 5b | [Browser review](implementation/05b-details.md) | Open and review one attempt without exposing the API credential. |
| 5c | [Local artifact retention](implementation/05c-retention.md) | Inspect an approved answer, change and check evidence after restart. Enforce expiry. |
| 5d | [Verification](implementation/05d-verification.md) | Record one independent decision. Preserve existing prerequisite checks. |
| 5e (later) | [Offline GEPA evidence](implementation/05-evidence.md) | Reconstruct an approved, scored training example without an external service. |
| 6 | [Acceptance and release gates](mvp-verification.md#release-gates) | Recheck all scenarios, publish measurements and list open gates. No automatic release. |

The [telemetry correction](implementation/05a2-telemetry.md) is independent of browser and retention work. Submission recovery is deferred. A timeout does not mean rejection; reuse the identical request and request ID.

See the [UI stack decision and page map](implementation/05a-dashboard.md#stack-decision) before changing any browser route.

## Start a session

Give each agent its own clean worktree, PR branch, brief and expected base commit. For an existing draft, check out its branch and verify the agreed base is an ancestor. For new work, branch from the approved `main` commit.

## Session rules

1. Read applicable repository instructions and the [specification](mvp-spec.md). Check the expected revision, clean worktree and prerequisite behavior.
   Stop on a mismatch. Do not share conversation history, writable directories, ports, credentials or test databases. Do not delegate further.
2. Write a failing regression test first. Implement the smallest complete change through the real caller in the existing Mix project.
   Use synthetic fixtures, temporary SQLite storage and loopback services. Never use live credentials, providers or deployments.
3. Run [baseline checks](mvp-verification.md#baseline-checks), the prompt checks and `git diff --check`. Keep existing protections and unrelated tests.
   Record evidence and gaps in your brief. Update shared instructions and [findings](mvp-verification.md#findings) during integration.
4. Return the base revision, changed files, test results, open gates and next prerequisite. Include the commit and PR if authorized.
   Stop for owner review. Never merge, start the next session or retry automatically.

## Completion

The owner explicitly starts each session and approves each merge. Use a fresh session for any retry.
Require all [acceptance scenarios](mvp-spec.md#acceptance-scenarios) and [release gates](mvp-verification.md#release-gates) before releasing the MVP.
Keep live trials separate. Obtain explicit provider, model and budget approval first.
