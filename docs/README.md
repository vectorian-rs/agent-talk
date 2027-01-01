# Agent Talk documentation

When work stops, a developer needs to know which task failed, what the agent received and what to retry. Agent Talk groups small tasks into workflows and records each attempt so the developer can trace the failure.

[Get started](../README.md) · [Understand the concepts](concepts.md) · [Inspect a plan](plans.md) · [Interpret attempt evidence](instrumentation.md) · [Check the stack](../agent-talk/stack.md)

## Where to look

Choose the question first. The section names describe where topics belong as they move. The links go to their current locations.

| Section | Reader's question | Current answers |
| --- | --- | --- |
| `explanation/` | How do tasks, workflows and phases fit together? | [Concepts](concepts.md), [why project status comes first](../agent-talk/design/mvp/project-status.md), [optional optimization with GEPA](gepa.md) |
| `reference/` | Which rules apply to plans, measurements and reviews? | [Plan format](plans.md#candidate-format), [instrumentation](instrumentation.md), [documentation review](reference/documentation.md) |
| `evidence/` | What did we measure, and under what conditions? | [Documentation baseline](evidence/documentation-baseline.md) |
| `roadmap/` | What problem does the MVP address, and what remains undecided? | [Idea](../agent-talk/idea-mvp.md), [specification](../agent-talk/spec-mvp.md), [feature plans](../agent-talk/execution-plans/mvp/) |
| `assets/` | Where can I see a worked example? | [Architecture](architecture.svg), [login idea](../examples/user-login/idea.md), [candidate plan](../examples/user-login/execution-plan.toml) and [workflow diagram](agent-talk.svg) |
| `archive/` | What did the first manual run ask agents to do? | [Procedure](../agent-talk/runs/mvp/project-status/README.md), [implementation input](../agent-talk/runs/mvp/project-status/implement.md) and [review template](../agent-talk/runs/mvp/project-status/review-code.template.md). These are snapshots, not assignments. |

## Which source to trust

| If you need to know… | Start here |
| --- | --- |
| What a feature must deliver | Match the [specification](../agent-talk/spec-mvp.md) to the feature plan's requirements and acceptance checks. A plan describes intent, not completion. |
| What the project is configured to run | Read [project configuration](../agent-talk.toml) for limits, overrides and pins. Follow those pins to [workflows](../agent-talk/workflows/workflows-d4a2cc8c4a68.toml) for order and failure routes, or [tasks](../agent-talk/workflows/tasks-aff02e27857f.toml) for prompts and commands. |
| What an agent receives | Start with the [selected prompts and context](concepts.md#task). For a specific attempt, inspect its recorded input, not today's [prompt library](../prompts/). |
| What currently works | Check the relevant [implementation](../lib/agent_talk/) and [tests](../test/) at the revision in question. The [CLI and API examples](plans.md#one-view-for-the-cli-api-and-ui) are proposals. |
| What actually happened | Inspect the attempt's input, result and findings. [Instrumentation](instrumentation.md) explains the measurements; it cannot tell you whether a particular check passed. |

## Project setup

Use [onboarding](../prompts/plan/onboard-project-1dc4d2441847.md) when setting up a project or changing its stack. Record the stack and define mise checks per component. Here the [root tasks](../mise.toml) and [documentation tasks](mise.toml) define the checks.

The [planning process](plans.md#from-project-to-feature) selects workflows for each feature. We use one plan and one pull request per feature. A specification describes behavior and measurable constraints. For example, listing enabled projects is a functional requirement. Returning 100 projects within one second would be a performance requirement, not a measured result.

Keep each task to one result. Aim for a few minutes of work and give the agent [only the context it needs](../prompts/build/precise-context-ecd7395515b3.md). The [develop example](concepts.md#workflow) shows how a failed check routes findings back to the right implementation task. The [project defaults](../agent-talk.toml) limit attempts per task.

## Repository root

- [README.md](../README.md) introduces Agent Talk and explains how to start the local interface.
- [AGENTS.md](../AGENTS.md) gives coding agents task boundaries and checks.
- [LICENSE.md](../LICENSE.md) records third-party notices and local changes.

## Adding documentation

Use the [review standard](reference/documentation.md) to choose the review depth and [check the change](reference/documentation.md#measure-the-change). The [baseline](evidence/documentation-baseline.md) records the starting measurements.

Move or add one topic at a time. Create its directory with the first page, update this index and fix incoming links together. Give each fact one home. Define a measurement in reference, explain how it works in explanation and keep dated results in evidence even when plans change.
