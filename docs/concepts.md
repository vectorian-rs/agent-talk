# Concepts

A specification can describe several features. Each feature has one execution plan, one tracking issue and one pull request. Each requirement has an ID and an acceptance scenario.

## Where definitions live

| Source | Defines |
| --- | --- |
| [Project configuration](../agent-talk.toml) | Active definition files, defaults, limits, command policy and project overrides. |
| [Workflows](../agent-talk/workflows/workflows-d4a2cc8c4a68.toml) | Phases, task order, recovery tasks and failure routes. |
| [Tasks](../agent-talk/workflows/tasks-aff02e27857f.toml) | Reusable agent and command definitions. |
| [Project stack](../agent-talk/stack.md) | Shared tools, versions, component directories and checks. A feature design describes only new decisions and contracts. |
| [Prompts](../prompts/) | Standalone instructions. A prompt does not load configuration or call another prompt. |
| [Execution plan](../agent-talk/execution-plans/mvp/01-project-status.toml) | A goal, requirements, checks and specific uses of workflows. |

Onboarding starts with bundled definitions. The project pins both files in `[definitions]`. Workflow, task and prompt filenames end in the first 12 lowercase hexadecimal characters of SHA-256 over the exact bytes. To change a definition, save the new version and update its pin.

## Phase

A phase groups workflows for display. The default order is Plan, Build, Deploy. A project can change the groups. Only dependencies determine what can start.

## Workflow

A workflow defines reusable steps for one result. The workflow file defines `develop` once:

```toml
[workflows.develop]
phase = "build"
tasks = ["implement", "verify", "review-code"]
on_failure = { verify = "implement", review-code = "implement" }
```

The executor turns this list into two dependencies. It resolves each name in `[tasks]`. A task definition can be reused. Each resulting task belongs to one workflow instance.

The [MVP plans](../agent-talk/execution-plans/mvp/) select it with `[workflows.develop]`. The [login plan](../examples/user-login/execution-plan.toml) needs three instances, so it names each one and sets `uses`:

```toml
[workflows.backend]
uses = "develop"
directory = "backend"
goal = "Implement the API and session checks against the agreed contracts."
write_paths = { implement = ["backend/"] }
```

This produces `backend.implement → backend.verify → backend.review-code`. A failed check offers a retry of `backend.implement`, never `frontend.implement`.

## Task

A task is the smallest action the executor can run and check separately. An `agent` gets one assembled input. A `command` runs one named mise task. Developer decisions are not tasks.

### One prompt

```toml
[tasks.review-idea]
executor = "agent"
prompt = { file = "prompts/plan/review-idea-d8b1ae8f8517.md" }
additional_prompts = []
```

The empty list is optional. This task gets one instruction file. The project supplies the idea as data in `files`, not as another instruction.

### Several prompts, one session

The project adds a writing convention to the bundled spec writer. The effective task includes:

```toml
[tasks.write-spec]
executor = "agent"
additional_prompts = [{ file = "prompts/docs/write-documentation-ste-9ea55ac35402.md" }]
prompt = { file = "prompts/plan/create-specification-from-idea-4e7a59441591.md" }
context = ["evidence"]
write_paths = ["agent-talk/spec-{name}.md"]
```

The executor appends the primary prompt after the additional prompts in list order. This is one attempt, not a series of agent calls. Use separate tasks when an intermediate result needs its own check, approval or retry.

### One prompt with selected context

```toml
[tasks.generate-plans]
executor = "agent"
prompt = { file = "prompts/plan/translate-spec-to-execution-plans-e95eef238452.md" }
context = ["workflows", "tasks"]
output = "execution-plans"
```

The project supplies the stack and spec once on `workflows.plan-features`. The executor replaces `{name}` with the [selected spec name](plans.md#from-project-to-feature). Both generation and review use them. The generic planner selects workflows. It does not merge configuration, look up prompts or choose executables.

| Agent field | Meaning |
| --- | --- |
| `prompt` | One inline string or `{ file = "…" }` with a SHA-256 prefix in the filename. |
| `additional_prompts` | Optional instructions in the same format. Omitted means `[]`. |
| `files` | Ordered `{ path = "…" }` selections, optionally with inclusive `start` and `end` lines. Workflow files precede task files. |
| `context` | Optional ordered data: `workflows` and `tasks` select effective definitions; `evidence` selects relevant prerequisite inputs, results, changes and decisions. No prior conversation. |
| `output` | Result format. Default: verdict and report. `execution-plans` adds the [plan contract](plans.md). |
| `write_paths` | Allowed project-relative files or directories ending in `/`. Default: read-only. |

Assignment, scope, files, context, feedback and output format are not reusable prompt text. [Instrumentation](instrumentation.md) records each part separately.

### Command

```toml
[tasks.verify]
executor = "command"
command = ["mise", "run", "verify"]
```

The only approved executable is `mise`. The executor inserts `-C backend` for the backend instance. It checks that `backend/mise.toml` defines `verify` and runs the argument array from the assigned worktree without a shell. A project cannot widen the allowlist. The status form binds approval to the resolved command and project `mise.toml` files from the root to the selected directory. If they change, reload and review before running. Review the mise files: the allowlist does not sandbox their contents.

## Run

A run records one execution of a plan. The CLI, UI and agents using the API share the same operations. A developer approves each transition, including retries. Ready tasks can run in parallel up to `max_concurrent_tasks`.

Each independent implementation branch has a persistent Git worktree. A retry starts a fresh Pi session there with the failed check's findings. It preserves prior changes. Recheck affected downstream tasks in dependency order.

`timeout_seconds` limits one attempt. `max_attempts` counts the first attempt and retries per task and run. Stop the affected branch at the limit. Each attempt records the plan revision in effect when it starts.
