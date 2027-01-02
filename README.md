# Agent Talk

Agent Talk runs project-defined workflows and records each attempt’s inputs, outputs, verdict and execution time. You can use these records to investigate failures and test which changes improve agent performance.

For example, run the same tasks with and without project tooling guidance. Keep the starting revision, model, available tools and acceptance checks fixed. Compare how often the first attempt passes, how many retries are needed and how long it takes to pass verification.

Run `mix deps.get` and `mix agent_talk.status --web` to inspect plans, run one approved task and review its evidence. Mix builds the native process helper with Rust 1.87+ and Cargo. See the [stack](agent-talk/stack.md) for prerequisites.

## Start a new or existing project

[Onboard a project](docs/onboarding.md) with [one standalone prompt](prompts/plan/start-or-revisit-project-a5433d077dac.md). Define the idea, record the stack and turn an accepted specification into feature proposals. No Agent Talk installation is needed for this conversation.

## Work with an operator

You can use the browser directly or start an interactive agent session with the [operator prompt](prompts/operator/operate-agent-talk-d7d5e18f8bf7.md). Give the operator a goal, not a workflow name. For example: “Find out why attempt 42 failed. Show me the evidence before proposing a retry.”

The operator can also research a question or prepare a workflow change with you outside Agent Talk. Only configured executions create attempts. The [operator guide](docs/README.md#operator-session) explains the local API and planned CLI execution and what to do when they are unavailable.

## How we use Agent Talk for feature development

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

[agent-talk.toml](agent-talk.toml) selects the active [workflows](agent-talk/workflows/workflows-e966fbbd5a0c.toml) and [tasks](agent-talk/workflows/tasks-c657bdb5d54e.toml) by hash. It also sets limits and project overrides. The [login example](examples/user-login/execution-plan.toml) uses the same `develop` workflow for three components.

| Phase | Workflow | Steps |
| --- | --- | --- |
| Plan | `onboarding` | Record the stack and configure component checks. |
| Plan | `specify` | Review the idea → write the spec → review the spec. Return findings to the writer. |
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
Idea + Stack + Concepts → reviewed draft → developer acceptance → draft plans
```

Start with [01-project-status.toml](agent-talk/execution-plans/mvp/01-project-status.toml). The [first feature](agent-talk/design/mvp/project-status.md) shows the project configuration before any task runs. See the [manual run](agent-talk/runs/mvp/project-status/README.md).

Each [MVP execution plan](agent-talk/execution-plans/mvp/) proposes one PR. The number shows dependency depth. Only `depends_on` sets the order, so an unrelated blocked plan does not delay a ready branch.

```mermaid
flowchart TD
  S[Project status] --> A[Plan preview]
  A --> D[Named checks] & C[Agent input]
  D --> B[Attempt history]
  B --> E[Comparison export]
  C & B --> F[Pi attempts]
  F --> P[Plan prerequisites] & G[Workflow runs]
  G --> H[Feature planning] & I[Review artifacts] & K[Local API]
  K --> J[Project CLI] & L[Web UI]
```

The [specification](agent-talk/spec-mvp.md#open-questions) lists unresolved decisions. A plan with `blocked_by` needs developer input before it or its dependents can run.

## Reference

- [Documentation index](docs/README.md) · [MVP idea](agent-talk/idea-mvp.md) · [Project stack](agent-talk/stack.md)
- [Configuration and evidence schemas](docs/schemas.md) · [Project tooling](agent-talk/tooling.md)
- [Plan format and controls](docs/plans.md) · [Instrumentation](docs/instrumentation.md)
- [Login workflow diagram](docs/agent-talk.svg) · [Architecture](docs/architecture.svg)

Run `mise run verify` for Cargo and ExUnit tests. For documentation, run `mise run docs-check` and `mise -C docs run verify`. See [what the checks cover and what to inspect manually](docs/reference/documentation.md#measure-the-change).
