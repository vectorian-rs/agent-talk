# Agent Talk documentation

Agent Talk runs the work you define in TOML and records each attempt in SQLite. You can see what went in, what came out and whether the feedback helped.

Start with [Concepts](concepts.md): **task, workflow, execution plan and attempt**.

- [Execution plans](plans.md) bind workflows to specific inputs and dependencies.
- [Instrumentation](instrumentation.md) describes the evidence to collect for each attempt.

## Operator session

Open the [operator prompt](../prompts/operator/operate-agent-talk-d7d5e18f8bf7.md). Paste its contents into a fresh interactive session, then add your request. The operator stays with you while individual workflow tasks run in separate sessions. It is not a fifth primitive or a background service.

| Request | What the operator does | Where the result lives |
| --- | --- | --- |
| “Continue plan run 12.” | Inspect that run, show the next eligible action, request approval and inspect the resulting attempt. | Agent Talk history. |
| “Would different tooling guidance help?” | Investigate with you. Propose a comparison. Stop at an answer unless you ask for a change. | Session notes or a report you request. |
| “Design a workflow for this check.” | Agree on the behavior, edit and verify the definitions with you, then open a draft PR if authorized. | Git and the PR, not a synthetic attempt. |

**Interface boundary.** Developers use the UI or CLI. The operator uses the local API. All three must show the same server decisions. The browser and [local API](../agent-talk/design/mvp/local-api.md) support supervised execution. The CLI supports status. If the running server lacks the API, open **Plans** or **Attempts** in the browser and share the relevant preview or evidence with the operator. A missing API is not permission to run tasks directly.

## Configure a project

[Onboard a new or existing project](onboarding.md) with one prompt before you have an execution plan.

For managed work, start with the [seven schemas](schemas.md). During onboarding, record the stack and [project procedures](../agent-talk/tooling.md). Select relevant guidance for each task. Keep tool access separate so you can test different guidance without changing what the agent can do.

## Where to look

Choose the question first. The section names describe where topics belong as they move. The links go to their current locations.

| Section | Reader's question | Current answers |
| --- | --- | --- |
| `explanation/` | How do tasks, workflows, plans and attempts fit together? | [Concepts](concepts.md), [why project status comes first](../agent-talk/design/mvp/project-status.md), [optional optimization with GEPA](gepa.md) |
| `reference/` | Which rules apply to plans, measurements and reviews? | [Plan format](plans.md#candidate-format), [instrumentation](instrumentation.md), [documentation review](reference/documentation.md) |
| `evidence/` | What did we measure, and under what conditions? | [Documentation baseline](evidence/documentation-baseline.md) |
| `roadmap/` | What problem does the MVP address, and what remains undecided? | [Idea](../agent-talk/idea-mvp.md), [specification](../agent-talk/spec-mvp.md), [feature plans](../agent-talk/execution-plans/mvp/), [MVP delivery and correction loop](mvp-delivery.md) |
| `assets/` | Where can I see a worked example? | [Architecture](architecture.svg), [login idea](../examples/user-login/idea.md), [candidate plan](../examples/user-login/execution-plan.toml) and [workflow diagram](agent-talk.svg) |
| `archive/` | What did the first manual run ask agents to do? | [Procedure](../agent-talk/runs/mvp/project-status/README.md), [implementation input](../agent-talk/runs/mvp/project-status/implement.md) and [review template](../agent-talk/runs/mvp/project-status/review-code.template.md). These are snapshots, not assignments. |

To decide whether a change improved delivery, see [Evaluating agent performance](evaluation.md). It explains how to count retries, failed assignments and review costs.

## Which source to trust

| If you need to know… | Start here |
| --- | --- |
| What a feature must deliver | Match the [specification](../agent-talk/spec-mvp.md) to the feature plan's requirements and acceptance checks. A plan describes intent, not completion. |
| What the project is configured to run | Read [project configuration](../agent-talk.toml) for limits, overrides and pins. Follow those pins to [workflows](../agent-talk/workflows/workflows-e966fbbd5a0c.toml) for order and failure routes, or [tasks](../agent-talk/workflows/tasks-c657bdb5d54e.toml) for prompts and commands. |
| What an agent receives | Start with the [selected prompts and context](concepts.md#task). For a specific attempt, inspect its recorded input, not today's [prompt library](../prompts/). |
| What currently works | Check the relevant [implementation](../lib/agent_talk/) and [tests](../test/) at the revision in question. Distinguish [current browser behavior](concepts.md#how-we-use-the-loop) from the [planned interfaces](plans.md#one-view-for-the-cli-api-and-ui). |
| What actually happened | Inspect the attempt's input, result and findings. [Instrumentation](instrumentation.md) explains the measurements; it cannot tell you whether a particular check passed. |

## How we use Agent Talk

We group our workflows into [Plan, Build and Deploy](concepts.md#how-we-use-the-loop). These are our engineering practices, not required phases.

We use three planning inputs to describe the product we want to build:

- [Idea](../agent-talk/idea-mvp.md) — who needs it, why and what success looks like.
- [Stack](../agent-talk/stack.md) — technical constraints.
- [Concepts for the specification](../agent-talk/concepts.md) — what the four primitives mean.

Our [planning process](plans.md#from-project-to-feature) turns these inputs into a specification. We review the specification before requesting execution plans, one per feature and pull request.

## Repository root

- [README.md](../README.md) introduces Agent Talk and explains how to start the local interface.
- [AGENTS.md](../AGENTS.md) gives coding agents task boundaries and checks.
- [LICENSE.md](../LICENSE.md) records third-party notices and local changes.

## Adding documentation

Use the [review standard](reference/documentation.md) to choose the review depth and [check the change](reference/documentation.md#measure-the-change). The [baseline](evidence/documentation-baseline.md) records the starting measurements.

Move or add one topic at a time. Create its directory with the first page, update this index and fix incoming links together. Give each fact one home. Define a measurement in reference, explain how it works in explanation and keep dated results in evidence even when plans change.
