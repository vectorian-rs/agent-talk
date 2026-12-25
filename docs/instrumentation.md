# Instrumentation

For any system where the operating parameters are important to keep within reasonable boundaries a sufficient measurement of running paramters must be collected.

Agent Talk Executor records each task execution so developers can compare inputs, costs and outcomes.

Resolve `files` against the working tree at the start of each execution, after prerequisites finish. A path alone selects the whole file. For a slice, use `{ path = "lib/result.ex", lines = [45, 80] }` for lines 45 through 80 inclusive (36 lines). Prefer the smallest selection that preserves meaning. Use full files and slices only; no implicit imports, glob expansion, or generated code maps.

Use project-relative paths. Reject missing inputs, paths escaping the project, invalid ranges, overlapping selections and mismatched prompt hashes before dispatch. A new output belongs in `write_paths`, not `files`. Reading a file does not grant permission to edit it. Command arguments are not injected context.

For an agent, start a fresh session. Assemble **one Markdown input** in this order:

1. **Instructions** — join the optional `additional_prompts` in order, then append the required `prompt`. Separate instructions with a blank line. Use strings verbatim and resolve `{ path }` to a complete, verified Markdown file. Reject blank instructions.
2. **Write scope** — list `write_paths` or state that the task is read-only.
3. **Context** — label each selection with its path and range, then fence its exact text as data. Use a fence longer than any matching run in the text.
4. **Feedback** — include relevant retry findings, not the previous conversation.
5. **Result** — request `OK` or `ERR` and a one-sentence summary first. Leave the remaining report to the prompt.

Store the exact input sent to the harness and a manifest of its ordered components with byte offsets and content hashes. This lets GEPA distinguish reusable instructions from task wording, file content and retry feedback even though the harness receives a single string. A changed draft is a changed input, not evidence that a different prompt worked better.

## Measurements

Compare files before and after each execution, not against Git `HEAD`. Record unavailable measurements as `null`, not zero.

Record every execution in SQLite, including failures. Link it to the project, run, task, plan snapshot and prompt versions. Record the effective `harness`, `model`, `effort`, `timeout_seconds` and `max_attempts` after applying task overrides. Use `null` for agent-only settings on command tasks. Collect these measurements automatically, not through task fields or agent estimates.

| Measurement                                   | Category   | What to record                                                                                              |
| --------------------------------------------- | ---------- | ----------------------------------------------------------------------------------------------------------- |
| `prompt_count`                                | Input      | One primary plus the number of additional prompts. Record role, order, source, path and hash per entry.     |
| `prompt_bytes, prompt_lines`                  | Input      | Size of each resolved entry and of the combined instructions, including separators.                         |
| `context_files, context_lines, context_bytes` | Input      | Distinct injected paths and total selected text. Keep path, range, source hash and size per selection.      |
| `input_bytes, input_lines`                    | Input      | Complete assembled harness input, including formatting and retry feedback.                                  |
| `input_tokens`                                | Input      | Input tokens reported across all model calls in this execution.                                             |
| `attempt_number`                              | Execution  | Sequence within this run and task, starting at one.                                                         |
| `elapsed_ms, approval_wait_ms`                | Execution  | Execution time and time awaiting approval, measured separately.                                             |
| `tool_calls, additional_files_read`           | Execution  | Call count and trace; count distinct observed file paths read outside the supplied set.                     |
| `cost, currency`                              | Execution  | Reported cost and currency for the execution.                                                               |
| `response_bytes, response_lines`              | Output     | Size of the final response or the command output streams, separate from file changes.                       |
| `output_tokens`                               | Output     | Output tokens reported across all model calls in this execution.                                            |
| `files_changed`                               | Output     | Distinct changed files, broken down by created, modified, deleted and renamed. Keep paths and change types. |
| `lines_added, lines_deleted`                  | Output     | Text additions and deletions per file and in total.                                                         |
| `execution_status, exit_code`                 | Result     | Completed, timed out, cancelled or failed to execute; command exit code when available.                     |
| `verdict, reason, summary`                    | Result     | OK or ERR, reason and summary. Preserve the raw response or command stdout and stderr.                      |
| `verification`                                | Evaluation | Link subsequent checks and review findings to the exact execution and artifact tested.                      |
| `approval`                                    | Evaluation | Link the developer's decision and timestamp to the artifact reviewed.                                       |

A completed review can correctly return `ERR`. Record the review's execution as completed and its verdict as `ERR`. A command passes on exit code zero. A timeout, malformed result or out-of-scope write forces `ERR`. The executor does not grade prose. Keep the original result even if a later check rejects the work.
