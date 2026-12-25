# Concepts

The following concepts are important for Agent Talk:

- Spec
- Prompt
- Task
- Workflow
- Execution plan
- Run
- Phase
- Executor

## Spec

A specification (spec) describes what the system must do and how to verify it. Functional requirements (FRs) describe behavior. Non-functional requirements (NFRs) set measurable constraints on that behavior.

- **FR:** The CLI lists enabled projects.
- **NFR:** For 100 enabled projects, the CLI returns the list within one second.

## Prompt

A prompt tells an agent what to do and how to judge the result. It can be inline text or a reference to a versioned Markdown file. For example, the [idea review prompt](../prompts/plan/review-idea-d8b1ae8f8517.md) asks the agent to identify decisions that would block a specification writer.

## Task

A task is the smallest unit of work the executor can run. It defines one outcome, the inputs needed to produce it and the files it may change. A task runs either an agent with a prompt or a command.

For example, the idea review task supplies the draft to the agent for review. It grants no write access, so the agent reports gaps without editing the draft.

### Task fields in TOML

Each `[[tasks]]` entry defines one task. Only `on_failure` and `additional_prompts` are optional among the fields that apply to its executor. Tasks can also override execution plan defaults.

| Field                | TOML type          | Applies to | Purpose                                                                                                   |
| -------------------- | ------------------ | ---------- | --------------------------------------------------------------------------------------------------------- |
| `id`                 | String             | Both       | Identify the task uniquely within the plan.                                                               |
| `executor`           | String             | Both       | Select `agent` or `command`.                                                                              |
| `depends_on`         | String array       | Both       | Require successful completion of these task IDs. An empty array starts a branch.                          |
| `on_failure`         | String             | Both       | Name the task to offer after failure. Omit to stop for inspection.                                        |
| `write_paths`        | String array       | Both       | Allow changes only to these project paths. An empty array means read-only.                                |
| `prompt`             | String or table    | Agent      | Primary instruction: inline text or a `{ path }` reference to a complete Markdown file.                   |
| `additional_prompts` | Array              | Agent      | Additional instructions in order, each in the same format as `prompt`. Defaults to `[]`.                  |
| `files`              | Inline table array | Agent      | Supply ordered project paths with optional inclusive line ranges. Use an empty array for no file context. |
| `command`            | String array       | Command    | Run the executable and arguments from the project root without a shell.                                   |

## Workflow

A workflow template groups related tasks for reuse. Each workflow in an execution plan is a concrete instance that delivers one change through one pull request (PR). Each task belongs to one workflow. When the PR merges, all tasks in that workflow move from `TBD` to `DONE`.

A workflow lists its task IDs. `depends_on` identifies prerequisites. `on_failure` identifies the task to repeat after a failed check.

For example, a planning workflow reviews an idea, writes a spec and verifies the resulting implementation plan. One PR delivers the reviewed artifacts.

## Execution plan

An execution plan is a TOML file listing workflows, task dependencies and retry rules for a scope of work, such as an MVP. It sets defaults for the harness, model, reasoning effort, timeout and maximum executions per task.

A task inherits each setting it does not override. `timeout_seconds` limits one execution. `max_attempts` includes the first execution and all retries.

One GitHub issue tracks the plan. Each workflow has a checklist item linked to its PR. The issue shows progress as workflows merge.

## Run

An execution is a single run of a task. A retry creates a new execution and preserves the previous result. For example, a review that returns `ERR` and a second review that returns `OK` after revision are two executions of the same task.

[Instrumentation](instrumentation.md) records each execution in SQLite. It captures the resolved instructions, file context, settings, tool calls, output, file changes, elapsed time, token usage when available and verdict. An `OK` verdict can unblock the next task, but only a merged PR marks the work `DONE`.

## Phase

A phase groups workflows by purpose. Plan, Build and Deploy are suggested phases. For example, the Build phase might include separate workflows for the API and CLI. Task dependencies, not phase names, determine execution order.

## Executor

The executor is the component that runs tasks at the developer's request through the CLI or UI. It checks dependencies, resolves settings and inputs, invokes the agent harness or command, enforces limits and records the execution. The developer approves each transition, including retries.

For example, when a review returns `ERR`, the executor shows the findings and waits for the developer to request another review.
