# Agent Talk

Agent Talk coordinates development tasks and records what happened on each attempt. A developer can see which check failed, what the agent received and whether a retry helped.

**Status:** Design proposal and initial feature plans. The executor is not implemented.

## Define once, use per feature

```text
Bundled workflows + project overrides       Spec + stack + contracts
                   │                            │
                   └── executor assembles input ┘
                                  ↓
                        planner selects workflows
                                  ↓
                     one plan per feature and PR
                                  ↓
                 executor resolves tasks for review
                                  ↓
                   approved run → attempts → evidence
```

Start with the [workflow definitions](defaults/agent-talk.toml). The [project file](agent-talk.toml) supplies local differences. The [login example](examples/user-login/execution-plan.toml) uses the same `develop` workflow for three components.

| Phase | Workflow | Steps |
| --- | --- | --- |
| Plan | `onboarding` | Record the stack and configure component checks. |
| Plan | `specify` | Review the idea → write the spec → define contracts. |
| Plan | `plan-features` | Generate plans → review plans. |
| Build | `develop` | Implement → verify → review code. |
| Build | `integrate` | Check the combined result. |
| Deploy | `investigate-env` | Inspect the target environment. |
| Deploy | `deploy` | Prepare → deploy → smoke test → review evidence. Offer rollback on failure. |

Phases group work for display. Dependencies control execution. Use only the workflows the feature needs.

An agent task can use [one prompt or several](docs/concepts.md#task). The executor assembles the instructions and selected context into **one input for one session**. A command task runs a named mise task instead.

## First implementation plans

Each file in [agent-talk/plans/](agent-talk/plans/) proposes one PR. Start with [plan preview](agent-talk/plans/plan-preview.toml). Arrows show prerequisites, not a required serial order.

```mermaid
flowchart TD
  A[Plan preview] --> B[Attempt history] & C[Agent input]
  B --> D[Named checks] & E[Comparison export]
  C & D --> F[Pi attempts]
  F --> G[Workflow runs]
  G --> H[Feature planning] & I[Review artifacts]
  H & I --> J[Project CLI]
  J --> K[Local API] --> L[Web UI]
```

The [specification](agent-talk/spec-mvp.md#open-questions) lists unresolved decisions. A plan with `blocked_by` needs developer input before it or its dependents can run.

## Reference

- [Product overview](docs/README.md) · [MVP idea](agent-talk/idea-mvp.md) · [Project stack](agent-talk/stack.md)
- [Plan format and controls](docs/plans.md) · [Instrumentation](docs/instrumentation.md)
- [Login workflow diagram](docs/agent-talk.svg) · [Architecture](docs/architecture.svg)

Run `mise -C docs run verify` to check documentation whitespace and SVG syntax. The root `mise run verify` requires the Mix project from the first feature.
