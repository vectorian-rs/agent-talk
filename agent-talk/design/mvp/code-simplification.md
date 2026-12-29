# Code simplification

A change to the Pi protocol currently affects the same module that starts the process. Running one approved task also builds inputs for other tasks. Opening one attempt loads definitions the page does not show. These are three separate problems. Address them in separate PRs, starting with Pi.

## 1. Isolate the Pi protocol

Keep `Pi.run/3` responsible for process setup, deadlines and cleanup. Move JSONL framing and state transitions to `Pi.Stream`. Separate input, tool and turn checks so each has one set of ordering rules. Let `Pi.Result` interpret the final state, exit status, usage and verdict.

Test the stream without starting a process. Feed the same events in whole lines and split chunks. Check valid and malformed streams, parallel tool completion, ordered results and incomplete output. Retain fake-process tests for arguments, timeout and cleanup. In the browser, approve one fake task and compare its output, trace and verdict with the saved attempt.

## 2. Assemble only the selected input at execution

Separate plan resolution from input assembly. Keep dependency and write-conflict checks in plan validation and named command checks in one command policy. Move shared file checks below both resolution and assembly so neither needs to call back into the other.

Keep the full browser preview. On submission, resolve again under the worktree lock, check readiness and assemble only the selected input with its current feedback and evidence. Never reuse the browser's bytes as authority. Compare the approval digest before recording an attempt.

Measure assembly calls and file reads separately for preview and submission. Confirm that changed inputs invalidate approval, while unchanged inputs produce identical Markdown, manifest and persisted bytes. A rejected submission must not start a process.

## 3. Read only the evidence a view needs

Keep transactions and attempt recording in `History`. Separate summary and detail queries from writes. Keep `Content` responsible for exact bytes and hashes. For detail views, avoid loading unused definitions or fetching the same content twice. Preserve complete evidence access and compatibility with existing databases.

Compare query counts on the same saved attempt. Open history, inspect the result, restart and reopen it. Check original bytes and hashes, missing values versus zero, and an empty project without a database. Reads must not write or start work.

## How to decide

Give each approved change its own execution plan, tests and independent review. Compare application and test LOC, function complexity and the relevant call counts against that PR's base. A file split alone is not evidence of improvement. Keep the existing interfaces, approval checks, measurement policies and SQLite schema. No new dependencies.
