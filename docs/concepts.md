# Concepts

## Spec

A specification (spec) describes what a feature must do and how to check it. Each requirement has an ID and at least one acceptance scenario.

## Prompt

A prompt tells an agent what to do and how to judge the result. It can be inline text or a reference to a versioned Markdown file. For example, the [idea review prompt](../prompts/plan/review-idea-d8b1ae8f8517.md) asks the agent to identify decisions that would block a specification writer.

## Task

A task is the smallest unit of work the executor can run and check separately. It specifies one result, the inputs and the files it can change.

The executor gives a prompt to an agent or runs a command. For example, the idea review task lets the agent read the draft and report gaps without changing the draft.

## Workflow

A workflow is a reusable group of tasks that produce one result. Each task belongs to one workflow.

For example, a backend workflow implements a change, runs tests and reviews the code. If a check fails, the implementation task gets the findings on the next attempt.

## Execution plan

An execution plan lists the workflows, tasks and execution settings for one feature. One GitHub issue tracks the plan. One pull request (PR) delivers the feature.

Task dependencies determine which tasks can start. Failure transitions identify which task to repeat after a failed check.

You can revise the plan without changing how the executor runs it. Each task execution uses the plan revision in effect when the task starts.

## Run

A workflow run includes all attempts to complete its tasks. A retry creates a new attempt and preserves the previous result.

[Instrumentation](instrumentation.md) records each attempt in SQLite. It links the inputs, output and verdict to the task, run and plan revision.

## Phase

A phase groups workflows by purpose. The three phases are Plan, Build and Deploy.

For example, the Build phase groups frontend, backend and infrastructure workflows. Integration tests start after all three workflows pass their checks.

## Executor

You give instructions and approvals to an agent. The agent can call the Agent Talk API. Your decisions are not tasks.

The executor runs the tasks in the plan. It checks dependencies and approvals before it starts each task. It runs independent tasks in parallel up to a fixed limit. It records each result and waits for your approval before a retry.

## Execution settings in TOML

The plan sets a fixed limit on parallel tasks with `max_concurrent_tasks`. Tasks can override the default harness, model, reasoning effort, timeout and attempt limit.

`timeout_seconds` limits each attempt. `max_attempts` counts the first attempt and all retries.

## Task fields in TOML

Each `[[tasks]]` entry defines one task. Only `on_failure` and `additional_prompts` are optional for the task types they apply to.

| Field                | TOML type          | Applies to | Purpose                                                                                                   |
| -------------------- | ------------------ | ---------- | --------------------------------------------------------------------------------------------------------- |
| `id`                 | String             | Both       | Identify the task uniquely within the plan.                                                               |
| `executor`           | String             | Both       | Select `agent` or `command`.                                                                              |
| `depends_on`         | String array       | Both       | List the tasks that must pass first. An empty array means no prerequisites.                               |
| `on_failure`         | String             | Both       | Name the task to offer after failure. Omit to stop for inspection.                                        |
| `write_paths`        | String array       | Both       | Allow changes only to these project paths. An empty array means read-only.                                |
| `prompt`             | String or table    | Agent      | Primary instruction: inline text or a `{ path }` reference to a complete Markdown file.                   |
| `additional_prompts` | Array              | Agent      | Additional instructions in order, each in the same format as `prompt`. Defaults to `[]`.                  |
| `files`              | Inline table array | Agent      | Supply ordered project paths with optional inclusive line ranges. Use an empty array for no file context. |
| `command`            | String array       | Command    | Run the executable and arguments from the project root without a shell.                                   |
