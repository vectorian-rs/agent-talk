# Deliver the MVP with Agent Talk

A developer needs to see where a workflow stalled, what the agent received and whether a correction worked. An isolated successful task cannot answer those questions. The first milestone is to deliver one Agent Talk feature with its implementation, failed check, correction and review linked in one recoverable run.

This proposal describes how to test the [MVP specification](../agent-talk/spec-mvp.md) against the [execution plans](../agent-talk/execution-plans/mvp/). It is not a record of a successful run.

## Why we use Agent Talk to build Agent Talk

When we tried to start the Local API task, Agent Talk showed the input but refused to run it. We had merged a prerequisite in [PR #78](https://github.com/vectorian-rs/agent-talk/pull/78), but Agent Talk had no record of its completion. Confirming a prerequisite against a verified revision does not approve the next task.

In a separate check, compilation succeeded but the task received `ERR` because the compiler wrote outside the approved paths. Agent Talk measures changes even in files Git ignores. Moving build output and dependencies outside the worktree let us compile without changing measured files.

## Test the correction loop

1. Use a disposable feature worktree with the executor fixes from [PR #83](https://github.com/vectorian-rs/agent-talk/pull/83) and linked workflows from [PR #84](https://github.com/vectorian-rs/agent-talk/pull/84). Configure the project’s build, dependency and temporary directories outside that tree. Preserve the SQLite history.
2. Run `mix agent_talk.status --web` and open [Project status](http://127.0.0.1:4000/status). Check the running version under Project settings or at `GET /api/version`. Verify the Git revision separately: a version string does not identify a commit.
3. Inspect the feature plan, confirm any outstanding prerequisites against matching merged revisions and check the allowed writes. Approve only the displayed implementation task.
4. Approve a deliberately failing verification check. Confirm that review stays blocked. Inspect the findings before approving a retry in the same worktree with a fresh agent session.
5. Approve verification again. After it passes, inspect the diff and check results before approving read-only review. Restart the server and compare the run ID, attempts, inputs, findings and changes with the original history.

Check stale approvals and attempt limits against [workflow-runs](../agent-talk/execution-plans/mvp/06-workflow-runs.toml). One successful run does not demonstrate isolation between parallel branches or cross-workflow routing.

## Deliver the interfaces

After `workflow-runs`, the [local API](../agent-talk/design/mvp/local-api.md), feature planning and artifact review can proceed independently. Once the API is ready, the full CLI and web UI can proceed in parallel. The [operator](README.md#operator-session) can use the API or CLI. All three must respect the same readiness, approval and retry rules.

Two decisions remain open: whether discovery should list only explicitly registered projects and whether acceptance should preserve the exact reviewed draft linked to its attempt. A passing review alone does not constitute developer acceptance.

`comparison-export` depends only on `attempt-history`. It is required for HIST-04 but does not block the loop. The proposed export includes evidence for review attempts the developer selects, without external logs or unrelated commands. GEPA optimization is outside the MVP.

## Deferred work

| Work | Revisit when |
| --- | --- |
| Harness abstraction, another CLI adapter and additional stdin modes | A second supported CLI needs them. Keep one process runner; keep agent policy out of Rust. |
| [PR #81](https://github.com/vectorian-rs/agent-talk/pull/81): Pi stream isolation, selected-input assembly and history query reduction | A delivery task needs the change or measurements show repeated work is material. |
| Output bounds, snapshot memory, query counts and timing instrumentation | Measure on real runs. Promote any failure that loses evidence, exhausts resources or prevents a run immediately. |
| Worktree, evidence and branch cleanup | Preserve SQLite history, unique findings and uncommitted work before removing reproducible artifacts or merged worktrees. |
| [PR #49](https://github.com/vectorian-rs/agent-talk/pull/49), comparison experiments and broader optimization | Preserve useful evaluation questions separately from the required MVP export. |
