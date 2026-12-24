# Plan

A `plan.toml` defines a directed graph of executable tasks. Dependencies determine which tasks can start, while failure transitions determine which tasks to repeat within the plan’s retry limits.

The developer writes `docs/idea.md`, then uses the Agent Talk CLI or UI to advance one task at a time. Each advance authorizes one attempt of a ready task. Editing a file or approving a transition is not a task and consumes no attempts.

## Example(plan-initial.md)

```toml
version = 1

[[tasks]]
id = "review-idea"
executor = "agent"
additional_prompts = ["prompts/plan/review-an-idea-53381b0f8d6b.md"]
prompt = ""
files = [{ path = "docs/idea.md" }]
write_paths = []
depends_on = []
timeout_seconds = 300
max_attempts = 3

[[tasks]]
id = "specify"
executor = "agent"
additional_prompts = ["prompts/plan/create-a-specification-from-an-idea-7fb82eb51220.md"]
prompt = """
Write docs/spec.md for the first version of Agent Talk. Give each requirement
a stable ID and a Given/When/Then scenario. Cover these outcomes:
- The CLI, API and UI each expose enabled projects and task state.
- After a failed review, revision and approval, SQLite retains both attempts,
  the findings, revised input and accepted Markdown.
- A developer can extract comparable GEPA examples without external logs
  or running an optimization search.
"""
files = [{ path = "docs/idea.md" }]
write_paths = ["docs/spec.md"]
depends_on = ["review-idea"]
on_failure = "review-idea"
timeout_seconds = 300
max_attempts = 3

[[tasks]]
id = "plan"
executor = "agent"
additional_prompts = ["prompts/plan/translate-spec-to-plan-eba0ea185c18.md"]
prompt = """
Write docs/plan.toml for the approved specification. Use docs/plan.md as a
format reference. Map each requirement ID to a task in its prompt and give
each scenario an observable check. Keep dependencies acyclic and retries
bounded. Include GEPA example extraction, not prompt optimization runs.
"""
files = [{ path = "docs/spec.md" }, { path = "docs/plan.md" }]
write_paths = ["docs/plan.toml"]
depends_on = ["specify"]
timeout_seconds = 300
max_attempts = 3

[[tasks]]
id = "parse-plan"
executor = "command"
command = ["python3", "-c", "import tomllib; p = tomllib.load(open('docs/plan.toml', 'rb')); raise SystemExit(not (isinstance(p.get('tasks'), list) and p['tasks'] and all(isinstance(t, dict) for t in p['tasks'])))"]
write_paths = []
depends_on = ["plan"]
on_failure = "plan"
timeout_seconds = 10
max_attempts = 3
```

If `review-idea` returns `ERR`, Agent Talk shows the questions and waits. The developer revises `docs/idea.md` and starts another review. Only an `OK` for the current draft unlocks `specify`.

## Task definition

Keep a field in TOML only if the executor uses it to run, constrain or measure the task. Put requirement references, acceptance criteria and evidence requests in the task prompt or reusable Markdown. If a command can check a condition, make it a command task.

Each `[[tasks]]` entry defines one task. Include the common fields and the fields for its executor. Only `on_failure` is optional.

| Field                | TOML type          | Applies to | Purpose                                                                                                   |
| -------------------- | ------------------ | ---------- | --------------------------------------------------------------------------------------------------------- |
| `id`                 | String             | Both       | Identify the task uniquely within the plan.                                                               |
| `executor`           | String             | Both       | Select `agent` or `command`.                                                                              |
| `depends_on`         | String array       | Both       | Require successful completion of these task IDs. An empty array starts a branch.                          |
| `on_failure`         | String             | Both       | Name the task to offer after failure. Omit to stop for inspection.                                        |
| `timeout_seconds`    | Positive integer   | Both       | Limit one attempt, excluding time waiting for approval.                                                   |
| `max_attempts`       | Positive integer   | Both       | Limit attempts in this run, including the first.                                                          |
| `write_paths`        | String array       | Both       | Allow changes only to these project paths. An empty array means read-only.                                |
| `prompt`             | String             | Agent      | Supply the task instructions, constraints and acceptance criteria.                                        |
| `additional_prompts` | String array       | Agent      | Load versioned Markdown files in order. Use an empty array for none.                                      |
| `files`              | Inline table array | Agent      | Supply ordered project paths with optional inclusive line ranges. Use an empty array for no file context. |
| `command`            | String array       | Command    | Run the executable and arguments from the project root without a shell.                                   |

Validate references, prompt hashes, positive limits and acyclic dependencies before execution. An input may be absent at planning time if a prerequisite declares it as an output. Failure routes are separate from dependencies. The developer approves each transition, including retries. Returning to an earlier task invalidates its downstream passes, not their history or attempt counts. Stop for inspection on timeout, exhausted attempts, or failure without a route. Run one task at a time per worktree so changes can be attributed to an attempt.

## From task to one harness input

Resolve `files` against the working tree at the start of **each attempt**, after prerequisites finish. A path alone selects the whole file. For a slice, use `{ path = "lib/result.ex", lines = [45, 80] }` for lines 45 through 80 inclusive (36 lines). Prefer the smallest selection that preserves meaning. Use full files and slices only; no implicit imports, glob expansion, or generated code maps.

Use project-relative paths. Reject missing inputs, paths escaping the project, invalid ranges, overlapping selections and mismatched prompt hashes before dispatch. A new output belongs in `write_paths`, not `files`. Reading a file does not grant permission to edit it. A command's arguments are not injected context: `parse-plan` reads the generated TOML but sends zero file lines to a model.

For an agent, start a fresh session. Assemble **one Markdown input** in this order:

1. **Instructions** — concatenate the verified Markdown files in `additional_prompts` in order.
2. **Task** — insert `prompt` verbatim.
3. **Write scope** — list `write_paths` or state that the task is read-only.
4. **Context** — label each selection with its path and range, then fence its exact text as data. Use a fence longer than any matching run in the text.
5. **Feedback** — include relevant retry findings, not the previous conversation.
6. **Result** — request `OK` or `ERR` and a one-sentence summary first. Leave the remaining report to the prompt.

Store the exact input sent to the harness and a manifest of its ordered components with byte offsets and content hashes. This lets GEPA distinguish reusable instructions from task wording, file content and retry feedback even though the harness receives a single string. A changed draft is a changed input, not evidence that a different prompt worked better.

## Instrumentation

Record every attempt in SQLite, including failures. Link it to the project, run, task, plan snapshot, prompt versions and model configuration. Collect these measurements automatically, not through task fields or agent estimates.

| Measurement                                   | Category   | What to record                                                                                              |
| --------------------------------------------- | ---------- | ----------------------------------------------------------------------------------------------------------- |
| `prompt_bytes, prompt_lines`                  | Input      | Size of the task prompt alone.                                                                              |
| `additional_prompt_count`                     | Input      | Number of reusable prompts, with path, hash, bytes and lines for each.                                      |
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

Measure changes **per attempt, not against `HEAD`**. Snapshot the project before and after execution, including existing uncommitted changes and new non-ignored files. Compare snapshots with Git-style `--numstat` and rename detection. Count a rename once, count binary files but mark their line counts unavailable, and sum only text additions and deletions. Flag incomplete totals. Keep executor logs and SQLite outside the measured files. A read-only review that changes nothing records `0 files, +0 / -0` even if an earlier task edited the draft.

For a read-only review, the response is the output. For a writing task, the diff is also part of the output. For a command, preserve the exit code and both output streams. A command has no harness input; record that measurement as `null`, not an empty prompt.

Compare similar tasks by first-attempt verification rate, attempts to approval, and total time and tokens to approval. Derive these from linked attempts, not the agent's self-assessment. Keep unverified results separate. File counts and line changes measure scope, not quality.
