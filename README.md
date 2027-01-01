# Agent Talk

Agent Talk coordinates development tasks and records what happened on each attempt. A developer can see which check failed, what the agent received and whether a retry helped.

Run `mix deps.get` and `mix agent_talk.status --web` to inspect plans, run one approved task and review its evidence. Mix builds the native process helper with Rust 1.87+ and Cargo. See the [stack](agent-talk/stack.md) for prerequisites.

## Define once, use per feature

```text
Pinned definitions + project overrides      Spec + stack + contracts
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

[agent-talk.toml](agent-talk.toml) selects the active [workflows](agent-talk/workflows/workflows-d4a2cc8c4a68.toml) and [tasks](agent-talk/workflows/tasks-aff02e27857f.toml) by hash. It also sets limits and project overrides. The [login example](examples/user-login/execution-plan.toml) uses the same `develop` workflow for three components.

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

Each idea has its own spec and set of execution plans. Several sets can progress in parallel with the same workflow and task definitions.

```text
agent-talk/idea-mvp.md → agent-talk/spec-mvp.md → agent-talk/execution-plans/mvp/
```

Start with [01-project-status.toml](agent-talk/execution-plans/mvp/01-project-status.toml). The [first feature](agent-talk/design/mvp/project-status.md) shows the project configuration before any task runs. See the [manual run](agent-talk/runs/mvp/project-status/README.md).

Each [MVP execution plan](agent-talk/execution-plans/mvp/) proposes one PR. The number shows dependency depth. Only `depends_on` sets the order, so an unrelated blocked plan does not delay a ready branch.

```mermaid
flowchart TD
  S[Project status] --> A[Plan preview]
  A --> B[Attempt history] & C[Agent input]
  B --> D[Named checks] & E[Comparison export]
  C & D --> F[Pi attempts]
  F --> G[Workflow runs]
  G --> H[Feature planning] & I[Review artifacts]
  H & I --> J[Project CLI]
  J --> K[Local API] --> L[Web UI]
```

The [specification](agent-talk/spec-mvp.md#open-questions) lists unresolved decisions. A plan with `blocked_by` needs developer input before it or its dependents can run.

## Reference

- [Documentation index](docs/README.md) · [MVP idea](agent-talk/idea-mvp.md) · [Project stack](agent-talk/stack.md)
- [Plan format and controls](docs/plans.md) · [Instrumentation](docs/instrumentation.md)
- [Login workflow diagram](docs/agent-talk.svg) · [Architecture](docs/architecture.svg)

Run `mise run verify` for Cargo and ExUnit tests. For documentation, run `mise run docs-check` and `mise -C docs run verify`. See [what the checks cover and what to inspect manually](docs/reference/documentation.md#measure-the-change).
