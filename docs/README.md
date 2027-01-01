# Agent Talk

Agent Talk runs the work you define in TOML and records each attempt in SQLite. You can see what went in, what came out and whether the feedback helped.

Start with [Concepts](concepts.md): **task, workflow, execution plan and attempt**.

- [Execution plans](plans.md) bind workflows to specific inputs and dependencies.
- [Instrumentation](instrumentation.md) describes the evidence to collect for each attempt.

## How we use Agent Talk

We group our workflows into [Plan, Build and Deploy](concepts.md#how-we-use-the-loop). These are our engineering practices, not required phases.

We use three inputs to describe the product we want to build:

- [Idea](../agent-talk/idea-mvp.md) — who needs it, why and what success looks like.
- [Stack](../agent-talk/stack.md) — technical constraints.
- [Concepts](../agent-talk/concepts.md) — what the four primitives mean.

Our [planning process](plans.md#from-project-to-feature) turns these inputs into a specification. We review the specification before requesting execution plans, one per feature and pull request.
