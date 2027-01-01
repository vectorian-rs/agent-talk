# Instrumentation

Agent Talk records each [attempt](concepts.md#attempt) so developers can compare inputs, costs and outcomes. This document describes the target record. A measurement is not necessarily available for every attempt.

For an agent, start a fresh session. Assemble **one Markdown input** in this order:

1. **Instructions** — join the optional `additional_prompts` in order, then append the required `prompt`. Separate instructions with a blank line. Use strings verbatim and resolve `{ file }` to a complete, verified Markdown file. Reject blank instructions.
2. **Assignment** — include the goal, applicable acceptance criteria and `write_paths`. State when the task is read-only.
3. **Context** — label each selection with its path and range, then fence its exact text as data. Use a fence longer than any matching run in the text. Append the requested `context` sections in order. On correction, `previous-output` includes the most recent output of the same task in this run. Omit it on the first attempt.
4. **Feedback** — on a retry, include the findings from the check that triggered it. Omit the previous conversation.
5. **Result** — request `OK` or `ERR` and a one-sentence summary first. Include the selected [output contract](plans.md#candidate-format) when specified. Otherwise leave the remaining report to the prompt.

Store large values once in SQLite, keyed by the SHA-256 hash of their exact bytes. Keep the plan revision, prompts, assembled input, feedback, output, tool traces and diff as separate values. Reference them by hash from each attempt.

Snapshot the project configuration, pinned definitions and declared whole-file inputs for the run. Keep range selections in the attempt input. In this project, those inputs can include the idea, stack, concepts and specification. Hash each resolved workflow and task definition separately. Store revisions by content hash, not filename.

Keep an ordered manifest of input components with byte offsets and hashes. Record the ordered prompt hashes separately from the assembled input hash. Changing files or feedback does not change prompt identity.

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
| `loop_count` | Execution | Attempt number for this task in this plan run, starting at 1. |
| `trigger_execution_id` | Execution | ID of the attempt that triggered the retry, or `null` for the first attempt. |
| `worktree` | Execution | Git worktree used for this attempt. |
| `elapsed_ms, approval_wait_ms`                | Execution  | Execution time and time awaiting approval, measured separately.                                             |
| `tool_calls, additional_files_read`           | Execution  | Call count and trace; count distinct observed file paths read outside the supplied set.                     |
| `cost, currency`                              | Execution  | Provider-billed total and currency. Unavailable if any turn has only a catalog estimate.                     |
| `response_bytes, response_lines`              | Output     | Size of the final response or the command output streams, separate from file changes.                       |
| `output_tokens`                               | Output     | Output tokens reported across all model calls in this execution.                                            |
| `files_changed`                               | Output     | Distinct changed files, broken down by created, modified, deleted and renamed. Keep paths and change types. |
| `lines_added, lines_deleted`                  | Output     | Text additions and deletions per file and in total.                                                         |
| `execution_status, exit_code`                 | Result     | Completed, timed out, cancelled or failed to execute; command exit code when available.                     |
| `verdict, reason, summary`                    | Result     | OK or ERR, reason and summary. Preserve the raw response or command stdout and stderr.                      |
| `verification`                                | Evaluation | Link subsequent checks and review findings to the exact execution and artifact tested.                      |
| `approval`                                    | Evaluation | Link the developer's decision and timestamp to the artifact reviewed.                                       |

A completed review can correctly return `ERR`. Record the review's execution as completed and its verdict as `ERR`. A command that completes with exit code zero returns `OK`. A nonzero exit returns `ERR`. A timeout, malformed result or out-of-scope write forces `ERR`. The executor does not grade prose. Keep the original result even if a later check rejects the work.

## Execution boundaries

Each agent attempt starts a fresh Pi session. Independent implementation branches use separate Git worktrees. A correction reuses its worktree without a reset. Git supplies the index and commit history.

Concurrent attempts must not share output. Each `AgentTalk.Harness` invocation starts a separate Elixir task with its own mailbox and Port. The native helper tags stdout and stderr separately. `Harness.run/3` returns a `Harness.Result` with both byte streams, the exit, timeout or launch error, and elapsed milliseconds. This duration covers the harness invocation. Attempt timing also includes adapter setup and cleanup. History identifies attempts by their execution ID, not a runtime PID. Named mise checks explicitly merge the streams into one transcript for history.

`AgentTalk.Harness.Pi` uses `Harness.stream/6` to parse only stdout as newline-delimited JSON. The Port owner validates the transcript and returns the evidence without copying the full parser state to the caller. Pi diagnostics return separately as stderr, not as assistant output or tool evidence. The parser state belongs to one invocation. A successful process exit does not override an incomplete stream or an agent verdict of `ERR`.

Each Erlang Port runs one `agent-talk-exec` process. The helper supplies null stdin to the child, streams output and enforces deadlines. On cancellation, it signals the unreaped child’s group. For attached descendants in other groups, it uses macOS audit tokens or Linux pidfds, never a bare descendant PID. Linux needs readable `/proc/<pid>/stat` and `/proc/<pid>/task/<tid>/children` records. Report unavailable discovery or identity checks as cleanup errors. Detached daemons are not contained.

SQLite stores bytes in `content(hash, data, size_bytes)`. An `executions` row identifies an attempt and its `loop_count`. For a plan task, `plan_attempts` links that execution to its plan run, optional `trigger_execution_id` and evidence. See the [attempt schema](schemas.md#6-attempt).
