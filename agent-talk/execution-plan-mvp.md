# Agent Talk MVP execution plan

The [MVP specification](spec-mvp.md) requires a developer to explain why an idea failed review, retrieve the version that passed and compare attempts using SQLite alone. The tasks below build that evidence trail, expose it through the required interfaces and check it against the acceptance scenarios. They do not run GEPA or implement a deployment workflow.

## Decisions and missing inputs

The developer must resolve these questions outside the task graph. Hold only the named tasks and their dependents. Record the answers in `agent-talk/spec-mvp.md` before dispatching affected tasks.

| Gate | Decision or input needed | Hold |
| --- | --- | --- |
| G1 | Define what enables a project and where to discover projects. Supply examples of enabled and disabled projects. | A14 |
| G2 | Identify the reviewed Markdown: the exact passing draft or a separate agent output. The current review prompt forbids rewriting. If a separate output is required, supply its production rule and pinned prompt before planning that change. | A13 |
| G3 | Decide whether starting a task approves the transition or approval and start are separate actions. Include retries and final acceptance. | A10, A13 |
| G4 | Define whether the developer chooses comparable attempts or the system enforces matching rules. If enforced, specify those rules. | A20 |
| G5 | Supply an example workflow and expected TOML plan, including how tasks identify the correction target. Specify how the planning agent is invoked and provide its versioned instructions. The spec-to-plan prompt plans implementation work, not runtime workflow expansion. | A02, A03 |
| G6 | Confirm the API transport and UI surface so their entry points and test drivers are known. | A17, A18, A19 |
| G7 | Provide an authenticated Codex CLI, a test project and permission to run a live review. Use recorded or simulated events for offline checks. | A23, C07 |

## Task conventions

- Paths are relative to the repository root. Each `A` row is one agent task. Its ordered prompt list is exactly `[prompts/dev/implement-code-ponytail-00a8a29b5d69.md]`. The goal and acceptance check are the task instructions. The idea-review prompt is runtime data, not a second implementation prompt.
- Each agent receives `AGENTS.md`, its cited rows from `agent-talk/spec-mvp.md`, any applicable gate answers, the listed inputs and the implementation files produced by its direct dependencies. After A01, include `mix.exs` and `test/test_helper.exs`. A dash means no additional input or dependency.
- A module stem `x` in **Writes** permits only `lib/agent_talk/x.ex` and `test/x_test.exs`. Other paths are literal. A01 owns build configuration. Use disposable test projects and databases; never edit the repository's real idea or prompt to simulate a retry.
- Each agent has **900 seconds** unless its row gives another limit. Add tests for the stated check. Run `mix test test/x_test.exs` for each named stem before handing off. For A21 run `mix test test/idea_review_test.exs`; for A22 verify default exclusion with `mix test test/live_review_test.exs` and leave live execution to C07. A23 is read-only. Check tasks below give independent command invocations. Limits here bound implementation work, not the timeouts in a user's plan.

## Implementation tasks

| ID | Requirements | Needs | Additional inputs | Writes | Goal and observable acceptance check |
| --- | --- | --- | --- | --- | --- |
| A01 | HIST-01, RUN-01 | — | `.gitignore` | `mix.exs`, `mix.lock`, `.gitignore`, `test/test_helper.exs`, `test/bootstrap_test.exs` | Create the minimal Elixir test project with TOML and SQLite support. `mix test test/bootstrap_test.exs` parses a TOML task and opens, writes and reopens a temporary SQLite database. |
| A02 | RUN-01 | A01 | G5 example and plan contract | `plan` | Load a concrete TOML plan. The fixture exposes verification's review prerequisite, the exact review prompt version and both time limits. Reject missing required values instead of guessing. |
| A03 | RUN-01 | A02 | G5 workflow, invocation and pinned instructions | `planner` | Invoke the planning agent and load its output through the plan reader. With a controlled agent response, verify the supplied workflow reaches the agent and the resulting plan matches the G5 example. Reject output that loses the review prerequisite. |
| A04 | HIST-01, HIST-02 | A01 | `docs/instrumentation.md` | `history` | Store attempts in SQLite under project, workflow run and task, with applicable prompt version and result. Reopen the database after `ERR` then `OK`; both attempts remain distinct and ordered. A command needs no prompt version. |
| A05 | HIST-02, HIST-03 | A04 | `docs/instrumentation.md` | `evidence` | Persist and retrieve exact prompt text and criteria, draft, assembled input, output, findings, file changes, calls, elapsed time and token usage by attempt. Edit source files and reopen SQLite; saved bytes match the originals and unknown usage remains null, not zero. |
| A06 | REV-01, HIST-02 | A02 | `prompts/plan/review-idea-d8b1ae8f8517.md`, `docs/instrumentation.md` | `review_input` | Resolve the pinned Markdown prompt and current `docs/idea.md` in a test project. Preserve the rubric and exact draft in the assembled input. A mismatched prompt hash prevents dispatch. |
| A07 | RUN-05 | A01 | — | `process` | Run an executable with arguments and a per-attempt deadline. Test a short real timeout and a controlled 60-second deadline: stop a still-running process, return `ERR` with the timeout reason and retain partial output. A process finishing in time retains its exit status. |
| A08 | RUN-06, HIST-02 | A07 | — | `command` | Execute a local verification command directly in the project root. With a missing file, a nonzero exit yields `ERR` and preserves stdout and stderr. With the file present, exit zero yields `OK`. |
| A09 | REV-01, HIST-03 | A07 | Codex CLI event format, `docs/instrumentation.md` | `codex` | Send the assembled input to a fresh Codex CLI invocation. Replay responses for `ERR` with an audience question and `OK`; retain the report, observed tool calls and reported tokens. Omitted usage is unknown. |
| A10 | RUN-02, RUN-03, RUN-04, VIS-02 | A02 | G3 | `transitions` | Compute eligible actions and current task states. With two ready tasks, authorize only the selected one. After `ERR`, block dependent verification. After either verdict, no successor or retry starts without the agreed developer action. |
| A11 | RUN-07, REV-02 | A02 | G5 correction route | `feedback` | Route findings to the designated correction task, not to unrelated tasks. A failed file check supplies the missing-file finding to implementation; a failed idea review supplies its questions to the next review. Routing alone starts nothing. |
| A12 | HIST-03 | A01 | `docs/instrumentation.md` | `measurements` | Measure elapsed time and compare working-tree contents immediately before and after an attempt. A pre-existing edit is not counted; a new edit is attributed to the attempt. Verify the observed read and edit calls and unavailable token count. |
| A13 | REV-03, HIST-02 | A05 | G2, G3 | `artifact` | Associate approval with the successful attempt's Markdown. After approval, change the working draft and retrieve the original approved bytes. A prior failed draft is not returned as approved. |
| A14 | VIS-01 | A01 | G1 examples | `projects` | Discover enabled projects using the agreed rule. With A and B enabled and C disabled, return only A and B. With none enabled, return an empty list. |
| A15 | RUN-02, RUN-03, RUN-04, RUN-05, RUN-06, RUN-07, REV-01, REV-02, HIST-01, HIST-02, HIST-03 | A05, A06, A08, A09, A10, A11, A12 | `lib/agent_talk/plan.ex`, `lib/agent_talk/history.ex` | `executor` | Connect one authorized task dispatch to one recorded attempt. Use the planned timeout, capture evidence and return control after the result. Test rejected dispatch without a process, a recorded timeout, command failure routed to correction, and an approved retry that rereads the draft without replacing attempt one. Limit: 1,200 seconds. |
| A16 | VIS-01, VIS-02, RUN-02, RUN-03, RUN-04, REV-03 | A13, A14, A15 | `lib/agent_talk/transitions.ex`, `lib/agent_talk/history.ex` | `cli` | Expose project listing, task inspection, selected task execution, approval, retry and Markdown retrieval through the CLI. Test the actual entry point: only A/B listed, failed review and blocked verification visible, only the chosen ready task starts, and approved Markdown is retrievable. |
| A17 | VIS-01, VIS-02 | A14, A10, A04 | G6 API contract | `api` | Expose project listing and task inspection through the API. Query its public entry point and verify A/B only, the failed review and the blocked dependent task. |
| A18 | VIS-01, VIS-02 | A14, A10, A04 | G6 UI contract | `ui` | Display enabled projects and task states in the UI. Exercise the rendered interface independently: A/B appear, C does not, and the failed review and blocked verification are distinguishable. |
| A19 | RUN-02, RUN-03, RUN-04, REV-02, REV-03 | A18, A15, A13 | G3, G6 | `ui`, `ui_actions` | Wire developer actions into the UI. Select one of two ready tasks; only that task runs. Verify blocked verification cannot run, a revised draft requires an approved retry, and successful approval exposes the reviewed Markdown. |
| A20 | HIST-04 | A05 | G4 | `evaluation` | Select attempts and extract examples from SQLite only. Seed two reviews of the same draft with different prompt versions and an unrelated command. Remove source files and logs; extract just the two reviews with their inputs, prompt versions, outputs, criteria, results and feedback. Do not run GEPA. |
| A21 | RUN-01, RUN-03, REV-01, REV-02, REV-03, HIST-01, HIST-02 | A03, A16 | `prompts/plan/review-idea-d8b1ae8f8517.md`, `lib/agent_talk/history.ex`, `lib/agent_talk/evidence.ex` | `test/idea_review_test.exs` | Build an offline end-to-end test through the CLI with controlled agent responses. Start with an otherwise complete draft missing its audience. Assert `ERR` and the question, add “solo developers”, approve retry, assert `OK` and approve. Reopen SQLite after changing the files. Verify both inputs, findings, verdicts and the approved Markdown. |
| A22 | RUN-01, REV-01, REV-02, REV-03, HIST-01, HIST-02 | A21 | `prompts/plan/review-idea-d8b1ae8f8517.md` | `test/live_review_test.exs`, `test/test_helper.exs` | Add an opt-in `:live` version of the review scenario using the real planner and Codex CLI. Exclude live tests by default. Verify the live test checks the actual audience question, revised draft, two verdicts and stored evidence, not exact generated prose. |
| A23 | RUN-01, REV-01, REV-02, REV-03, HIST-01, HIST-02 | A22 | G7, `test/live_review_test.exs` | — | Inspect the live-test setup against the approved project and Codex configuration without changing files or starting a review. Report whether it uses the intended pinned prompt, isolated data and real executables. Stop if any prerequisite is missing. |

## Verification tasks

Each `C` row is a command task. Run from the repository root with the listed dependencies' outputs and the Mix project as inputs. No tracked files may change. Allow only build caches, disposable fixtures and temporary databases. Require exit zero and at least one executed test per named suite; a skipped live test is not a pass.

| ID | Requirements | Needs | Command | Limit | Acceptance |
| --- | --- | --- | --- | --- | --- |
| C01 | RUN-01, RUN-03, REV-01, REV-02, REV-03, HIST-01, HIST-02 | A21 | `mix test test/idea_review_test.exs` | 120 s | The offline review passes on attempt two and the first attempt survives. |
| C02 | RUN-02, RUN-03, RUN-04, RUN-05, RUN-06, RUN-07, HIST-03 | A15 | `mix test test/executor_test.exs test/process_test.exs test/command_test.exs test/measurements_test.exs` | 180 s | Blocked tasks never start, timeouts and command failures retain evidence, and corrections receive findings. |
| C03 | VIS-01, VIS-02, RUN-02, RUN-03, RUN-04, REV-03 | A16 | `mix test test/cli_test.exs` | 120 s | CLI scenarios pass independently. |
| C04 | VIS-01, VIS-02 | A17 | `mix test test/api_test.exs` | 120 s | API scenarios pass independently. |
| C05 | VIS-01, VIS-02, RUN-02, RUN-03, RUN-04, REV-02, REV-03 | A19 | `mix test test/ui_test.exs test/ui_actions_test.exs` | 180 s | UI visibility and developer actions pass independently. |
| C06 | HIST-01, HIST-02, HIST-03, HIST-04 | A20 | `mix test test/history_test.exs test/evidence_test.exs test/evaluation_test.exs` | 120 s | Reopened history yields the selected examples without logs or the command attempt. |
| C07 | RUN-01, REV-01, REV-02, REV-03, HIST-01, HIST-02 | A23, C01 | `mix test --include live test/live_review_test.exs` | 600 s | The live review produces the two recorded attempts and retrievable approved Markdown. |

## Failure handling and completion

A failed check stops that branch. Keep its output and the failing fixture. Offer the findings to the owner of the failing behavior: C01 to A21, C02 to A15, C03 to A16, C04 to A17, C05 to A19, C06 to A20 and C07 to A22. If the failure is in a prerequisite, route it to that prerequisite's owner rather than weakening the test. Missing credentials or decisions go back to the developer. After approval, repeat the corrected task, its affected dependents and their checks. Failure routes are not start dependencies.

The MVP is verified when C01–C07 pass. The plan covers all 16 requirement IDs. Each start dependency points to an earlier task; independent branches can proceed while a decision is pending.
