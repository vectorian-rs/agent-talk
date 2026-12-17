# From specification to result

A planner defines the work. You select one task and start a fresh session. A reviewer checks the evidence. See the [auth workflow](../WORKFLOW.md).

[Preview v1 tasks locally](tasks.md#preview-one-task-now). The files below are examples, not an active plan. The [planned server operations](mvp-spec.md#planned-task-api) are not available yet.

## 1. Specification

Write a short Markdown document in Git. State the problem, observable behavior, boundaries and decisions shared across tasks. Describe what happens on both success and refusal. Resolve missing choices with the owner before splitting the work. Use an existing specification when possible.

For example, [project discovery](mvp-spec.md#project-discovery) must work from any subdirectory without a project argument. A copied project ID must not select another checkout. The client and server agree on the bytes to hash and their representation before either is built. The examples use lowercase hexadecimal.

## 2. Task

An atomic task produces **one independently reviewable result in a fresh session**. Keep focused checks with the change. Split when the output, authority or evidence changes, not at an arbitrary number of files.

During interactive planning, review the spec, [project settings](../examples/checkout/project.json), catalog and relevant source. Propose a dependency-ordered set. Save each reviewed definition as `.agent-talk/tasks/<id>.json` in Git. Do not commit status, attempt IDs, approval or a plan state file.

| Example | What can be accepted independently? | Depends on |
|---|---|---|
| [ROOT-1](../examples/checkout/ROOT-1.json) | Derive the checkout identity locally. | — |
| [ROOT-2](../examples/checkout/ROOT-2.json) | Resolve only matching registrations. | — |
| [ROOT-3](../examples/checkout/ROOT-3.json) | Report whether the client and server agree. | ROOT-1 and ROOT-2 |

Use the [task v1 JSON Schema](../priv/schemas/task-v1.schema.json). All top-level fields are required. No extra fields, duplicate JSON keys or blank prose.

| Field | Meaning |
|---|---|
| `version`, `id`, `target` | `1`, unique task label and one project target. |
| `depends_on` | Distinct earlier IDs in input order. `[]` means no earlier output is required. |
| `harness`, `model`, `tools` | Requested aliases and harness capabilities. `[]` requests no tools. No credentials, executables or shell arguments. |
| `prompts` | One activity first, then explicit catalog references. Select stacks from the target and tool guidance from the project. No implicit additions. `tooling/git` grants no permissions. |
| `task_description` | The work to perform. See below. |

Keep the description short. Write each entry as a single line of prose.

- **`objective`**: state the one change or artifact.
- **`acceptance`**: list observable conditions. For example, “When another checkout copies the ID, the server refuses the request without revealing the registered path.”
- **`check`**: describe an independent check and the evidence to return. This is prose, never a command to execute automatically.
- **`context`** (optional): list relevant repository-relative file paths. Use trees, signatures and slices to find them during planning. Don't paste whole files into the task.
- **`constraints`** (optional): list project-specific limits, exclusions or reasons to stop.

Validate every task, including unselected ones, before preview. Reject unknown targets, incompatible or unavailable prompts, repeated IDs and missing, forward or self dependencies. The old [array format](tasks.md#older-array-format) derives guidance differently; never interpret its `tools` as harness permissions.

## 3. Execution

**Preview:** resolve only the selected task's public instructions with the pinned catalog and its base-first renderer. Append the task last: `# Task ID (target)`, objective, then Context, Constraints, Acceptance and Check. Omit absent sections. Use UTF-8, LF, blank lines between sections and one final newline. Preserve list order and ignore JSON object key order. Compare [ROOT-1's rendered input](../examples/checkout/ROOT-1.preview.md) with its definition. A local preview does not load file contents, start a session or authorize work.

**Planned server behavior:**

1. Bind the reviewed ordered set, spec and settings to immutable revisions. Validate paths against regular files in the pinned source tree. Refuse missing files, symlinks and escapes. One active plan per project lives in SQLite. A Git merge never activates tasks or carries progress between plans.
2. For one explicit request, resolve the registered checkout, harness, model, tools and effective permissions. Refuse unavailable or unauthorized requests. Bind each dependency to a specific attempt, output and evidence from that plan, never the latest retry.
3. Include applicable project instructions once and resolved input references before the final task. Never include sibling descriptions. Record the effective instruction order, revisions, resolved configuration and renderer. Recheck the [two pins and separate authority](mvp-spec.md#requests) before launch.
4. Launch only the reviewed snapshot. Independent tasks may share files: readiness does not guarantee safe concurrent writes. No automatic dispatch, retry, approval or promotion.

Identical resolved inputs must reproduce the application-generated bytes. Neither a task file alone nor identical inputs guarantee the same model answer.

## 4. Result

Keep three facts separate:

| Fact | Recorded by | Meaning |
|---|---|---|
| Execution | CLI and hub today | Attempt ID, duration, exit status and optional prompt and usage details. The planned server also records input identity and output references. |
| Report | Agent | For a structured profile, return a [v1 report](../priv/schemas/report-v1.schema.json) with `summary`, `evidence` and `untested`. The profile selects the report version. |
| Assessment | Independent reviewer | Compare the candidate and evidence to acceptance. Record the decision separately from the agent's claims. |

The [report validator](../lib/agent_talk/task_definition.ex) checks JSON structure only. The [sample report](../examples/checkout/report.json) is structurally valid but lacks a refusal check. It cannot establish full acceptance. A missing or malformed required report is incomplete. Exit zero and a valid report are not verification or approval. Keep private content under the [retention policy](mvp-spec.md#r3-keep-local-evidence-for-verification-and-gepa).

See the [research and local context measurements](research/task-format.md) for the trade-offs behind this design.
