# Concepts

The spec defines what the features must do. The planning agent applies the project's workflows to the spec. The result is a plan of concrete tasks. The Elixir orchestrator runs those tasks, not the workflows.

## Configuration

The proposed configuration combines two TOML files. A project can work without a user file.

| File | Purpose |
| --- | --- |
| `~/.config/agent-talk/config.toml` | Define optional defaults, reusable tasks, and workflows for your projects. |
| `agent-talk.toml` at the repository root | Define the project's tasks, workflows, and overrides. |

### Resolution

Project settings override user settings. Combine task and workflow definitions by name. If both files define the same name, use the complete project definition. Never merge task arrays.

Resolve each prompt path relative to the file that declares it. Keep the project's shared configuration and prompts in Git. Review commands from an unfamiliar project before you allow execution.

## Prompt

A prompt gives an agent reusable instructions. Prompts do not load other prompts. The workflow and its task definitions select the prompts.

Name each prompt `prompts/<domain>/<verb>-<object>-<hash>.md`. The directory identifies the area of work: `dev` for development or `docs` for documentation. The filename starts with the action so related tasks sort together.

Use the first 12 hexadecimal characters of the SHA-256 hash of the file contents as the prompt ID. Use relative paths in the configuration and content IDs in the plan. Check each hash against the file contents before you use the prompt. A move changes the path, not the ID. Update the configuration after a move.

| Domain | Prompt | When to use it |
| --- | --- | --- |
| Development | [Implement code](../prompts/dev/implement-code-9badd22a32e1.md) | Use Ponytail to make the smallest complete change. The default level is `full`. See the [MIT license](../prompts/dev/ponytail.LICENSE). |
| Development | [Review simplicity](../prompts/dev/review-simplicity-109c3aeb92eb.md) | Check reuse, clarity, efficiency, and design. |
| Development | [Simplify code](../prompts/dev/simplify-code-037f810bd6e9.md) | Simplify nesting, functions, names, duplication, and conditions. Run the full test suite after each simplification. |
| Documentation | [Review documentation](../prompts/docs/review-documentation-30949edf57f6.md) | Report findings on changes under `docs/` without editing files. |
| Documentation | [Write documentation](../prompts/docs/write-documentation-3006aee046e8.md) | Write technical prose in Simplified Technical English. |

During onboarding, record conventions for each area of the repository. Include only instructions the task needs. For example, omit a separate Astro prompt if the frontend prompt already covers those rules.

Use Review simplicity alone for findings only. To allow edits, authorize them in the task scope. Include both prompts in the plan:

```toml
prompts = ["037f810bd6e9", "109c3aeb92eb"]
```

## Spec

A spec describes the requirements for one or more features. You can start with an idea from a conversation, a Markdown note, or both.

### Feature

A feature is a capability that the project delivers. Group related features in one spec if they share a scope. A minimum viable product (MVP) is one example. Give each feature its own section.

### Requirement

A functional requirement (FR) describes what a feature does. A non-functional requirement (NFR) describes a quality or a constraint. Give each requirement a unique ID within the spec. The plan uses this ID to refer to the requirement.

### Schema

Use Markdown for the spec. Name the file `spec-<scope>.md`.

| Element     | Format              | Purpose                                         |
| ----------- | ------------------- | ----------------------------------------------- |
| Scope       | `# <scope>`         | Name the scope of the spec.                     |
| Feature     | `## <name>`         | Group the requirements for one feature.         |
| Requirement | `### <ID>: <title>` | Identify one behavior or constraint.            |
| Scenario    | `WHEN` and `THEN`   | Describe the condition and the expected result. |

### Example: `spec-mvp.md`

```markdown
# Result validation MVP

The MVP runs independent validations and reports all errors to the caller.

## Callback execution

### FR-01: Invocation count and order

WHEN a caller supplies two callbacks to `Result.validate_fanout`,
THEN the function calls each callback exactly once, from left to right.

### NFR-01: VM compatibility

WHEN the caller uses either supported VM configuration,
THEN the callback count and order stay the same.

## Error reporting

### FR-02: Combined errors

WHEN both callbacks return errors,
THEN `Result.validate_fanout` returns both errors in callback order.
```

## Workflow

A workflow is an ordered list of reusable tasks with one measurable goal. Plan workflows produce specs and plans. Build workflows change and check the project. Deploy workflows release a build and check the result.

Use a separate workflow for a different goal. For example, a cleanup workflow can remove unused code while preserving the behavior of the remaining code.

### Reusable tasks

Define each operation once in a named TOML table. A task has one executor: an agent, a command, or a person. A reusable task defines the operation. A concrete task states the goal, scope, and acceptance criteria for one use of that operation.

### Example: `agent-talk.toml`

This example assumes the project's root `mise.toml` exposes `backend:verify`. The project keeps the command details in mise, not in a second command registry.

```toml
[execution]
timeout_seconds = 300
max_attempts = 3
max_concurrent_tasks = 4
max_pending_reviews = 3

[tasks.implement]
executor = "agent"
prompts = ["prompts/dev/implement-code-9badd22a32e1.md"]

[tasks.verify]
executor = "command"
command = "mise run backend:verify"

[tasks.review]
executor = "agent"
prompts = ["prompts/dev/review-simplicity-109c3aeb92eb.md"]

[workflows.backend-feature]
goal = "Pass backend verification with no unresolved simplicity findings."
tasks = ["implement", "verify", "review"]

[workflows.backend-feature.on_failure]
verify = "implement"
review = "implement"
```

### Order and transitions

The `tasks` array sets the order. The order of the TOML tables has no effect. Workflows contain tasks, not other workflows.

A workflow can supply shared `prompts`, such as project-specific Elixir conventions. Use only the prompts that apply to each agent task. Commands and human decisions need no agent prompts.

The planning agent converts the array into dependencies. These dependencies must not form a cycle. Only a failure transition can return work to an earlier task. Each return counts toward the attempt limit.

In this example, a failed check or a rejected review returns the work to `implement`. A successful review ends the workflow.

## Plan

A plan contains the tasks for one spec. The planning agent applies one or more workflows to the requirements. It gives each task a goal, acceptance criteria, and the context it needs.

Use the same scope name for the plan and the spec. For example, `plan-mvp.toml` refers to `spec-mvp.md`.

### Task

A concrete task is the smallest unit of execution. Its goal states the expected result. Its scope limits what the executor can change. Its acceptance criteria state how to check the result.

A requirement describes the feature. The acceptance criteria for a task describe the evidence that the change meets the requirement. For example, the spec defines the order of the callbacks. The regression test must detect an incorrect order.

The planning agent writes the acceptance criteria in each task. The plan reviewer uses the requirement IDs to compare the tasks with the spec in Git. If a requirement changes, the reviewer uses its ID to find the tasks that the change affects.

The building agent and the code reviewer use the acceptance criteria in the task. The orchestrator does not read the spec to get these criteria.

### Schema

Use TOML for the plan. Name the file `plan-<scope>.toml`. Add one `[[tasks]]` table per task.

| Field          | Type             | Purpose                                                        |
| -------------- | ---------------- | -------------------------------------------------------------- |
| `id`           | String           | Identify the task within the plan.                             |
| `executor`     | String           | Select `agent`, `command`, or `human`.                         |
| `command`      | String           | Specify the command for a command task.                        |
| `goal`         | String           | State the outcome of the task.                                 |
| `requirements` | Array of strings | Link the task to requirement IDs for review and traceability.  |
| `depends_on`   | Array of strings | Identify the tasks that must finish first.                     |
| `prompts`      | Array of strings | Select reusable instructions by content hash.                  |
| `acceptance`   | Array of strings | State what demonstrates that the task is complete.             |
| `scope`        | Array of strings | Define what the agent may and may not change.                  |
| `files`        | Array of tables  | Select the [file references](#file-selection) the agent needs. |
| `write_paths`  | Array of strings | List the repository files the task can change.                 |

### Write ownership

The `files` array selects what the agent reads. It does not grant permission to edit. List each file the task can create, change, or delete in `write_paths`. Use `write_paths = []` for a read-only task.

Only one active task can own a file in a worktree. If two tasks need to change the same file, run them in sequence.

A task cannot change its own prompts, workflow, acceptance criteria, or verification rules. A separate workflow can propose changes for future runs.

### Transitions and workflow references

A dependency specifies which task must finish first. A transition specifies which task to repeat after a failure or rejection. Use task IDs from the plan for both.

| Field | Type | Purpose |
| --- | --- | --- |
| `on_failure` | String | Identify the task to repeat after a failure or rejection. |
| `timeout_seconds` | Integer | Limit the duration of one automated attempt. |
| `max_attempts` | Integer | Limit attempts for this task, including the first attempt. |
| `workflow` | String | Record the content hash of the workflow for comparison. |
| `workflow_task` | String | Identify the original task in that workflow. |

The transitions and workflow references are optional. The planning agent copies the effective limits into each automated task. A task-specific limit overrides the execution setting. The orchestrator reads the plan without reading the workflow.

### Example: `plan-mvp.toml`

This example assumes that the function already meets all three requirements. One regression test covers both features. The task uses the requirement IDs. It does not need a separate list of features.

```toml
[[tasks]]
id = "T1"
executor = "agent"
timeout_seconds = 300
max_attempts = 3
goal = "Add regression coverage for Result.validate_fanout."
requirements = ["FR-01", "NFR-01", "FR-02"]
depends_on = []
prompts = ["9badd22a32e1"]
write_paths = ["test/result_test.exs"]

acceptance = [
  "The test fails if either callback runs zero times or more than once.",
  "The test fails if the second callback runs before the first.",
  "The test fails if the function drops or reverses the two distinct callback errors.",
  "The test passes under both supported VM configurations."
]

scope = [
  "Change tests only.",
  "Reuse the existing test infrastructure.",
  "Do not change production code or dependencies."
]

files = [
  { path = "test/result_test.exs", mode = "full" },
  { path = "lib/result.ex", mode = "codemap" }
]
```

## Precise context

Context is the information an agent needs for a task. The task specifies which information to include. You do not need a separate document for the context.

### File selection

Include `files` in every task. Use `files = []` if the task needs no existing files. Select only the parts of each file that the agent needs.

| Mode      | What the agent gets                                                                                  |
| --------- | ---------------------------------------------------------------------------------------------------- |
| `full`    | The complete file when the task needs the implementation.                                            |
| `codemap` | The signatures and types when the task needs only the interface.                                     |
| `slice`   | A line range. For example, `lines = [45, 80]` includes lines 45 through 80. Line numbers start at 1. |

### File reference schema

| Field   | Type                  | Purpose                                            |
| ------- | --------------------- | -------------------------------------------------- |
| `path`  | String                | Identify the file relative to the repository root. |
| `mode`  | String                | Select `full`, `codemap`, or `slice`.              |
| `lines` | Array of two integers | Give the first and last line for `slice` only.     |

### Context assembly

The planning agent selects the prompts and the file references. The Elixir orchestrator gets the prompt text and the selected code from the current revision.

If a reference is missing or ambiguous, the orchestrator does not start the session. It reports the task ID and the reference.

The orchestrator gives the agent a task with these items:

- The goal
- The acceptance criteria
- The scope and writable paths
- The prompt text
- The selected code
- The failure report or review findings for a retry

The orchestrator omits the IDs, dependencies, and hashes. The agent does not need the planning transcript or unrelated tasks.

## Execution

An attempt is one execution of a task. An agent uses a session. A command runs as a local process. A person makes a decision, such as approval.

### Session boundaries

Keep related edits and local test runs in one implementation attempt. Write a unit test. Check that it fails for the expected reason. Change the code until the test and the build pass. Do not weaken the test to get a pass.

The verification command checks the result independently. The reviewer gets a fresh session and the current diff. If verification fails or the reviewer rejects the change, start a new implementation session. Keep the worktree and pass on the relevant findings, not the conversation.

### Backpressure

Backpressure limits new work when the review queue fills. The example allows four concurrent automated tasks across the project. At three pending reviews, pause work that would add to the queue. Continue reviews so the queue can drain. Resume new work when the queue falls below the limit.

### Limits and exit conditions

Start with 300 seconds per automated attempt. Local test runs do not reset the timer. Human approval time does not count toward this limit.

The example allows three attempts per task, including the first. A retry does not reset other tasks' attempt counts.

| Condition | Action |
| --- | --- |
| Timeout | Stop the attempt at its time limit. Record the timeout separately from a failed check. |
| Exhaustion | Stop the loop before a task exceeds its attempt limit. Report the blocker. |
| Pause | Stop new work in the affected queue. Let active attempts finish. |
| Cancellation | Stop the run at the user's request. Do not start another attempt. |

Stop for inspection after a timeout or a failure without a transition. A user can pause, resume, or cancel a run.

### Result and handoff

Keep one result per attempt. Pass only the evidence and findings the next task needs. For example, a failed check can return this result:

```toml
status = "failed"
summary = "The function returned the errors in reverse order."
evidence = ["Expected [first, second]. Got [second, first]."]
untested = ["The second VM configuration did not run."]
```

The orchestrator records the task ID, attempt number, revision, changed files, and command exit status where applicable. A missing result does not count as a pass.

### Measurements

Show each attempt on the timeline. Record its duration, result, token use, and cost. Mark unavailable measurements as unknown. Show human waiting time separately.

Measure feedback latency from the end of implementation to the check or review result. Report review rejections as a fraction of completed reviews. Track retries, timeouts, and input tokens per task.

### Workflow improvement

Compare results by workflow hash, task name, and prompt ID. Use a separate workflow to evaluate changes to prompts, limits, or task order. Compare similar tasks before and after the change. Check that faster runs still meet the same acceptance criteria.
