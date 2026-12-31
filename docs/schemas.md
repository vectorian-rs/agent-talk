# Configuration and evidence schemas

To test whether guidance helps an agent, separate what the agent **can do**, what it **receives** and what it **did**. Pi exposes tools. Mise defines project procedures. Agent Talk supplies the selected inputs and records the result.

These seven contracts describe one system. Only [task, workflow, execution plan and attempt](concepts.md#definition-and-execution) are execution primitives. **Target** marks a contract that the executor or UI does not yet support. Do not copy target fields into active configuration.

## 1. Tooling

**Source:** [agent-talk/tooling.md](../agent-talk/tooling.md). This is optional project knowledge, not a settings file.

During onboarding, inspect `mise tasks --all` in the root and `mise -C <directory> tasks --all` for each component. Check each local `mise.toml` to distinguish inherited tasks from overrides. Listing a task does not approve it. Report missing procedures instead of inventing commands.

Use one `# Project tooling` heading. Group entries by purpose under `##` headings. Each bullet gives a literal mise invocation from the root, a short description and any important limits. Keep the implementation in mise. Pi supplies descriptions of its own tools. Preserve local notes on subsequent onboarding passes. Today, maintain this file manually. The configured onboarding task cannot write it yet.

Select guidance with the existing `files` property. For example, this project override gives implementation the verification section but not the measurement section:

```toml
[tasks.implement]
files = [{ path = "agent-talk/tooling.md", start = 8, end = 10 }]
```

Check the rendered input after edits: ranges select lines, not headings. To supply the whole document, omit both bounds. For no guidance, omit this selection from all input sources. Do not put project commands in a reusable prompt. A read-only reviewer can inspect verification evidence without receiving a shell.

## 2. Project

**Source:** [agent-talk.toml](../agent-talk.toml). The project selects definitions and supplies local policy.

| Table | Contract |
| --- | --- |
| `definitions` | `tasks` and `workflows` are project-relative TOML paths ending in `-<hash>.toml`. The hash is the first 12 lowercase hex digits of SHA-256 over the exact bytes. |
| `defaults` | Shared task settings. Resolve the required limits and agent settings below before launch. |
| `execution` | `approved_commands = ["mise"]` and a positive integer `max_concurrent_tasks`. This limit does not enable parallel dispatch. |
| `tasks.<id>`, `workflows.<id>` | Optional overrides of existing IDs. Merge tables by key; replace lists and scalar values. Unknown IDs are errors. |

Resolve task settings in this order: defaults → pinned task → project override. Then apply the execution plan's permitted instance bindings. A plan cannot replace the project command policy.

**Target — project tool limit.** Optional `execution.allowed_tools` is a list of distinct names from `read`, `grep`, `find`, `ls`, `edit`, `write`, `bash`. It limits every agent task. Omission retains the current scope limits. An empty list permits no tools. The developer controls this limit, not the agent, tooling document or optimizer.

## 3. Task

**Source:** [pinned tasks](../agent-talk/workflows/tasks-aaf89c61943b.toml), one `[tasks.<id>]` table per definition.

| Field | Contract after resolution |
| --- | --- |
| `executor` | `agent` or `command`. |
| `timeout_seconds`, `max_attempts` | Positive integers. The initial attempt counts as one. A limit is not approval to retry. |
| `write_paths` | Optional list of worktree-relative paths. A trailing `/` selects a directory tree. Default `[]` means no writes. |
| `command` | Command only. Literal array `["mise", "run", "<local-task>"]`. The instance supplies the directory and optional arguments. |
| `harness`, `model`, `effort` | Agent only. `pi`, a model identifier and a thinking level: `off`, `minimal`, `low`, `medium`, `high`, `xhigh` or `max`. |
| `prompt`, `additional_prompts` | Agent only. One required instruction and an optional ordered list prepended to it. Each is nonblank text or `{ file = "<pinned-markdown-path>" }`. Use the same hash rule as definitions, with `.md`. |
| `files` | Optional ordered agent inputs. Each has a relative `path` and optional inclusive, one-based `start` and `end`. Missing bounds mean first or last line. |
| `context` | Optional ordered names: `workflows`, `tasks`, `evidence`, `previous-output`. The last selects the most recent output of this qualified task in this run. Omit it on the first attempt. Retry findings stay separate. |
| `output` | Optional nonblank instructions for the agent after the required verdict and summary. The executor does not grade the content. |

**Current Pi launch:** read-only tasks receive `read`, `grep`, `find`, `ls`. A nonempty write scope also enables `edit`, `write`, `bash`. The command-task policy does **not** restrict commands issued inside Pi's `bash` tool. Write scope is checked against observed changes, not enforced by a shell sandbox.

**Target — explicit session tools.** `tools` is an optional agent task list. For example, allow editing without a shell on an implementation task with a write scope:

```toml
[execution]
allowed_tools = ["read", "grep", "find", "ls", "edit", "write", "bash"]

[tasks.implement]
tools = ["read", "grep", "find", "ls", "edit", "write"]
files = [{ path = "agent-talk/tooling.md", start = 8, end = 10 }]
```

- Omitted `tools`: use the current scope-based list, restricted by the project limit.
- Explicit list: use exactly those tools in order. Reject duplicates, unknown names, wildcards, tools outside either limit and tool settings on command tasks. Never silently add a tool.
- `tools = []`: launch Pi with `--no-tools`. Otherwise pass the resolved names to `--tools`. A missing field and an empty list have different meanings.
- Show the resolved list in the preview, bind it to the approval and record it with the attempt. A change requires a new approval. Markdown never sets launch flags.

## 4. Workflow

**Source:** [pinned workflows](../agent-talk/workflows/workflows-d4a2cc8c4a68.toml). The top-level `phases` list defines display groups. Each `[workflows.<id>]` references one `phase` and a nonempty ordered `tasks` list of task IDs.

`OK` advances to the next task or completes the workflow. Optional `on_failure` maps a task ID to a local target. Without a route, `ERR` stops the workflow. A correction can return to the same or an earlier step; repeat the affected checks. Optional `recovery` lists tasks outside the normal sequence. Declaring a recovery route does not run it automatically.

Optional `files` and `directory` supply shared inputs and a command working directory. See the [configured example](concepts.md#how-we-use-the-loop). Task, workflow and phase names have no special execution meaning.

## 5. Execution plan

**Source:** `agent-talk/execution-plans/<name>/<level>-<id>.toml`. The [plan field table](plans.md#candidate-format) defines the required `[plan]` fields, optional prerequisites and blockers, and one or more `[workflows.<instance>]` bindings.

Use `instance.task` to identify a step. Bind `{name}` in selected paths. Assemble workflow files, instance files and task files in that order. Instance write scopes replace task scopes by task ID. A blocked plan has no launch action. The current browser requires a separate approval for every step and retry within one workflow.

## 6. Attempt

**Source:** `.agent-talk.sqlite3`. An attempt is one execution, not a mutable task status. See [instrumentation](instrumentation.md) for units and availability.

| Record | Evidence |
| --- | --- |
| `workflow_runs`, `executions` | Workflow, worktree, attempt ID, task, count, definition, start, duration, execution status, exit code, verdict, reason, changes and output. |
| `plan_runs`, `plan_attempts` | For plan tasks: revision and configuration snapshots, resolved definitions, triggering attempt, ordered prompt hashes, input manifest, exact input, feedback, traces, diff and available usage. |
| `content` | Exact bytes and size keyed by full SHA-256. Later edits must not change earlier evidence. |

Record failed checks and corrections separately. Distinguish unavailable data from zero. The tools actually called are not the list offered to the agent. **Target:** retain that resolved list alongside the task settings. Use the existing input manifest for selected tooling text, not a second copy of the tooling document.

## 7. Dashboard

**Target — project configuration in `agent-talk.toml`.** During onboarding, identify the stack, agree on the measurements and units, then map each row to existing evidence or a project measurement task. Omit the dashboard if none are needed. Do not infer metrics from programming language names.

```toml
[[dashboard.rows]]
label = "Execution time"
unit = "ms"
field = "elapsed_ms"

[[dashboard.rows]]
label = "Application size"
unit = "lines"
task = "measure.size"
field = "application_lines"
```

Rows appear in declaration order. Require a unique nonblank `label`, a `unit` and a `field`. Without `task`, read a numeric measurement from the selected attempt. With `task`, use the named `instance.task` command from the same plan run. Its selected successful attempt must have returned a JSON object with that numeric field. `measure.size` is illustrative, not a configured task here.

Show the source attempt ID for each value. Ask for a selection if multiple attempts match. Missing, failed or nonnumeric results are unavailable. Compare like units and definitions only. Show baseline, candidate and candidate minus baseline. Viewing a dashboard never runs a collector. The project owns language-specific counting rules.

## Compare guidance

Compare one pair at a time: default tools versus selected tools without guidance (target), then no guidance versus project guidance with identical tools, then project guidance versus revised guidance.

For a guidance comparison, start each trial from the same source revision in a fresh worktree. Vary only the declared guidance selection or its text. Keep the assignment, model, effort, available tools, limits and checks fixed. Inspect the assembled inputs and tool traces: omitting guidance from the input does not prevent an agent from reading the file itself.

Compare first-pass verification, retries, total execution time through verification and available usage across repeated trials. Include failures that never passed. A change to tool access is a separate experiment. [GEPA](gepa.md) can propose alternative text outside the execution loop; it cannot grant permissions or approve a run.
