# Concepts

Agent Talk is a configuration-driven execution engine. The project defines what the work means. Agent Talk runs it and records what happened.

```text
Input → Execution → Output + Verdict
  ↑                     │
  └────── Feedback ─────┘
```

A task produces an output and a verdict. The workflow uses the verdict to continue, send findings back as feedback or stop. Execution policies limit which attempts can run.

## Definition and execution

**Three declarative primitives in TOML. One runtime primitive in SQLite.**

| Primitive | Responsibility |
| --- | --- |
| Task | Define a unit of work: inputs, executor and expected outputs. |
| Workflow | Compose tasks and define transitions based on verdicts. |
| Execution plan | Instantiate workflows with concrete inputs, dependencies and execution policies. |
| Attempt | Record one task execution, its inputs, outputs, verdict and instrumentation. |

## Where definitions live

[Project configuration](../agent-talk.toml) selects the [task](../agent-talk/workflows/tasks-83ccda3828db.toml) and [workflow](../agent-talk/workflows/workflows-d4a2cc8c4a68.toml) definitions and supplies defaults and overrides.
Each pin includes the first 12 hexadecimal characters of the file’s SHA-256 hash. Update the pin when the file changes.

Our project groups workflows into phases for display. Dependencies determine what can start, not phase names.

A task can appear in more than one workflow. Our project uses `verify` in both `develop` and `integrate`.
The workflow defines the order of its tasks, where to send failures and which tasks run only after a failure.

An [execution plan](../agent-talk/execution-plans/mvp/01-project-status.toml) selects the workflows and supplies inputs for a specific run.

## Task

A task defines **what should happen**.

```text
Task
├── Executor (agent | command)
├── Inputs
│   ├── Prompts
│   ├── Files
│   ├── Artifacts
│   └── Feedback
└── Expected outputs
```

An agent receives one or more prompts and the selected inputs in one fresh session. A command task runs an approved command.

An artifact is an output another task can use, such as a Markdown report. The task describes the expected output. The attempt records the actual result.

For agents, `output` is plain text describing the expected result, not a built-in format name. Use `context = ["previous-output"]` to include the last result from the same task in this run. The first attempt has no previous output.

## Workflow

A workflow defines **how work progresses**.

```text
Workflow
├── Tasks
└── Transitions
    ├── OK  → next task or complete
    └── ERR → another task, retry or stop
```

## Execution plan

An [execution plan](plans.md) defines **what work to execute**.

```text
Execution plan
├── Workflow instances
├── Input bindings
├── Dependencies
└── Execution policies
```

For example, the [login plan](../examples/user-login/execution-plan.toml) uses the same `develop` workflow for different components. Each instance has its own directory and write scope.

## Attempt

An attempt records **what actually happened**.

```text
Attempt
├── Resolved inputs
├── Actual outputs
├── Verdict (OK | ERR)
├── Instrumentation
└── Triggering attempt (optional)
```

A retry never replaces the failed attempt. We can compare their inputs, outputs and [timing](instrumentation.md).

## How we use the loop

Plan, Build and Deploy are our project’s choices, not built-in steps.

| Phase | Workflow | Normal sequence | Failure route |
| --- | --- | --- | --- |
| Plan | `plan-features` | Generate plans → review plans | Send review findings back to generation. |
| Build | `develop` | Implement → verify → review code | Send verification or review findings back to implementation. |
| Deploy | `deploy` | Prepare → deploy → smoke test → review release | If deployment or the smoke test fails, route to rollback and stop. |

For example, we define this workflow in TOML:

```toml
[workflows.develop]
phase = "build"
tasks = ["implement", "verify", "review-code"]
on_failure = { verify = "implement", review-code = "implement" }
```

The task list defines the normal order. If verification or review fails, the findings go back to `implement`.
A retry uses the same worktree and repeats verification before review.

The same verdict can lead to different actions. A failed check can mean **try again** in one workflow and **roll back and stop** in another. The project defines that choice in TOML.

**Current scope:** The browser runs one ordered workflow with approval for each attempt. The deployment example describes a configured recovery route, not automatic rollback. Approving a plan for unattended execution is a goal, not current behavior.
