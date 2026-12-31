# Agent Talk

Agent Talk runs the work you define in TOML and records each attempt in SQLite. You can see what went in, what came out and whether the feedback helped.

Start with [Concepts](concepts.md): **task, workflow, execution plan and attempt**.

- [Execution plans](plans.md) bind workflows to specific inputs and dependencies.
- [Instrumentation](instrumentation.md) describes the evidence to collect for each attempt.

## Operator session

Open the [operator prompt](../prompts/operator/operate-agent-talk-ddceab74a9b1.md). Paste its contents into a fresh interactive session, then add your request. The operator stays with you while individual workflow tasks run in separate sessions. It is not a fifth primitive or a background service.

| Request | What the operator does | Where the result lives |
| --- | --- | --- |
| “Continue plan run 12.” | Inspect that run, show the next eligible action, request approval and inspect the resulting attempt. | Agent Talk history. |
| “Would different tooling guidance help?” | Investigate with you. Propose a comparison. Stop at an answer unless you ask for a change. | Session notes or a report you request. |
| “Design a workflow for this check.” | Agree on the behavior, edit and verify the definitions with you, then open a draft PR if authorized. | Git and the PR, not a synthetic attempt. |

**Interface boundary.** Developers use the UI or CLI. The operator uses the local API. All three must show the same server decisions. Today the browser supports supervised execution; the CLI supports status. The workflow HTTP/JSON API and CLI execution are planned. Until the API is available, open **Plans** or **Attempts** in the browser and share the relevant preview or evidence with the operator. A missing API is not permission to run tasks directly.

## Configure a project

Start with the [seven schemas](schemas.md). During onboarding, record the stack and [project procedures](../agent-talk/tooling.md). Select relevant guidance for each task. Keep tool access separate so you can test different guidance without changing what the agent can do.

## How we use Agent Talk

We group our workflows into [Plan, Build and Deploy](concepts.md#how-we-use-the-loop). These are our engineering practices, not required phases.

We use three inputs to describe the product we want to build:

- [Idea](../agent-talk/idea-mvp.md) — who needs it, why and what success looks like.
- [Stack](../agent-talk/stack.md) — technical constraints.
- [Concepts](../agent-talk/concepts.md) — what the four primitives mean.

Our [planning process](plans.md#from-project-to-feature) turns these inputs into a specification. We review the specification before requesting execution plans, one per feature and pull request.
