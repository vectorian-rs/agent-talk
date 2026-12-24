# Concepts

## Spec (FR+NFR)

## Task

## Workflow

## Execution

execution-plan.md

```toml
# Execution header
```

```toml
# workflow1
```

```toml
# workflow2
```

```toml
# workflow3
```

## Executor (agent-talk cli or ui)

## Stage | Phase

## Suggested phases

- Plan, Build, Deploy

The planning phase of the project that executes the plan section of Set of features can be planned together like (POC, MVP, v1 etc.). Build and deploy really depends on the stack.

## Task definition

Keep a field in TOML only if the executor uses it to run, constrain or measure the task. Put requirement references, acceptance criteria and evidence requests in the task prompt or reusable Markdown. If a command can check a condition, make it a command task.

Each `[[tasks]]` entry defines one task. Include the fields below for its executor and any overrides of the plan defaults. `on_failure` and `additional_prompts` are optional. Every agent task requires `prompt`, even when `additional_prompts` is present. Command tasks use neither field.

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

Validate references, prompt hashes, positive limits and acyclic dependencies before execution. Reject cycles between workflows as well as between tasks. An input may be absent at planning time if a prerequisite declares it as an output. Failure routes are separate from dependencies. The developer approves each transition, including retries. Returning to an earlier task invalidates its downstream passes, not their history or attempt counts. Stop for inspection on timeout, exhausted attempts, or failure without a route. Run one task at a time per worktree so changes can be attributed to an attempt.

## From task to one harness input

Resolve `files` against the working tree at the start of **each attempt**, after prerequisites finish. A path alone selects the whole file. For a slice, use `{ path = "lib/result.ex", lines = [45, 80] }` for lines 45 through 80 inclusive (36 lines). Prefer the smallest selection that preserves meaning. Use full files and slices only; no implicit imports, glob expansion, or generated code maps.

Use project-relative paths. Reject missing inputs, paths escaping the project, invalid ranges, overlapping selections and mismatched prompt hashes before dispatch. A new output belongs in `write_paths`, not `files`. Reading a file does not grant permission to edit it. Command arguments are not injected context.

For an agent, start a fresh session. Assemble **one Markdown input** in this order:

1. **Instructions** — join the optional `additional_prompts` in order, then append the required `prompt`. Separate instructions with a blank line. Use strings verbatim and resolve `{ path }` to a complete, verified Markdown file. Reject blank instructions.
2. **Write scope** — list `write_paths` or state that the task is read-only.
3. **Context** — label each selection with its path and range, then fence its exact text as data. Use a fence longer than any matching run in the text.
4. **Feedback** — include relevant retry findings, not the previous conversation.
5. **Result** — request `OK` or `ERR` and a one-sentence summary first. Leave the remaining report to the prompt.

Store the exact input sent to the harness and a manifest of its ordered components with byte offsets and content hashes. This lets GEPA distinguish reusable instructions from task wording, file content and retry feedback even though the harness receives a single string. A changed draft is a changed input, not evidence that a different prompt worked better.

## Instrumentation

Record every attempt in SQLite, including failures. Link it to the project, run, task, plan snapshot and prompt versions. Record the effective `harness`, `model`, `effort`, `timeout_seconds` and `max_attempts` after applying task overrides. Use `null` for agent-only settings on command tasks. Collect these measurements automatically, not through task fields or agent estimates.

| Measurement                                   | Category   | What to record                                                                                              |
| --------------------------------------------- | ---------- | ----------------------------------------------------------------------------------------------------------- |
| `prompt_count`                                | Input      | One primary plus the number of additional prompts. Record role, order, source, path and hash per entry.     |
| `prompt_bytes, prompt_lines`                  | Input      | Size of each resolved entry and of the combined instructions, including separators.                         |
| `context_files, context_lines, context_bytes` | Input      | Distinct injected paths and total selected text. Keep path, range, source hash and size per selection.      |
| `input_bytes, input_lines`                    | Input      | Complete assembled harness input, including formatting and retry feedback.                                  |
| `input_tokens`                                | Input      | Input tokens reported across all model calls in this attempt.                                               |
| `attempt_number`                              | Execution  | Sequence within this run and task, starting at one.                                                         |
| `elapsed_ms, approval_wait_ms`                | Execution  | Execution time and time awaiting approval, measured separately.                                             |
| `tool_calls, additional_files_read`           | Execution  | Call count and trace; count distinct observed file paths read outside the supplied set.                     |
| `cost, currency`                              | Execution  | Reported cost and currency for the attempt.                                                                 |
| `response_bytes, response_lines`              | Output     | Size of the final response or the command output streams, separate from file changes.                       |
| `output_tokens`                               | Output     | Output tokens reported across all model calls in this attempt.                                              |
| `files_changed`                               | Output     | Distinct changed files, broken down by created, modified, deleted and renamed. Keep paths and change types. |
| `lines_added, lines_deleted`                  | Output     | Text additions and deletions per file and in total.                                                         |
| `execution_status, exit_code`                 | Result     | Completed, timed out, cancelled or failed to execute; command exit code when available.                     |
| `verdict, reason, summary`                    | Result     | OK or ERR, reason and summary. Preserve the raw response or command stdout and stderr.                      |
| `verification`                                | Evaluation | Link subsequent checks and review findings to the exact attempt and artifact tested.                        |
| `approval`                                    | Evaluation | Link the developer's decision and timestamp to the artifact reviewed.                                       |

A completed review can correctly return `ERR`. Record the review's execution as completed and its verdict as `ERR`. A command passes on exit code zero. A timeout, malformed result or out-of-scope write forces `ERR`. The executor does not grade prose. Keep the original result even if a later check rejects the work.

Count physical text lines, including blank lines and a final unterminated line. An empty file has zero lines. Count a path once even if two slices are supplied. These counts describe the input Agent Talk delivered, not the model's hidden context or which lines it used. Unknown measurements are `null`, not zero.

## Prompt
