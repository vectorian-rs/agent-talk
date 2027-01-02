# Agent Talk MVP specification

## Purpose and scope

When an agentic workflow stalls, a solo developer needs to know which tasks took repeated attempts, why they failed and which prompts they used. Without that history, the developer cannot tell whether a prompt change helped. Agent Talk must preserve enough evidence to compare attempts and prepare evaluation examples for GEPA without consulting external logs.

The [MVP](idea-mvp.md) supports project-defined phases and workflows. Orchestration and instrumentation are equally important. Plan, Build and Deploy are examples, not fixed execution rules. GEPA optimization is out of scope.

## Terms

A **phase** groups workflows by purpose. A **workflow** groups tasks for one result. A **feature plan** lists the workflows, task dependencies and failure transitions for one pull request. A **plan run** can span several workflow runs. Each **attempt** executes one task.

## Requirements and acceptance scenarios

### Project and task visibility

Check the current project before any run exists. Check discovery and live task state separately.

| ID | Requirement | Given | When | Then |
| --- | --- | --- | --- | --- |
| VIS-03 | Inspect the [current project configuration](design/mvp/project-status.md) in the CLI and UI. | The project has a configuration and two pinned TOML files, but no execution plans or history. | The developer runs `mix agent_talk.status` or opens `/status`. | Both show the same settings, phases, workflows, tasks, failure routes and recovery tasks. No configured task runs. |
| VIS-01 | List Agent Talk-enabled projects. | Projects A and B are enabled; C is not. | The developer lists projects. | The list contains A and B only. |
| VIS-02 | Show the current state of every task in a project. | A review returned `ERR` and a dependent task has not started. | The developer inspects the project. | The review shows the failed result and the dependent task shows that it cannot start. |

Run VIS-01 and VIS-02 through the CLI, API and UI independently. The UI groups tasks by phase and workflow.

### Planning and execution

| ID | Requirement | Given | When | Then |
| --- | --- | --- | --- | --- |
| RUN-01 | Resolve one [plan](../docs/plans.md) per feature. | Two features use a pinned workflow with a project override. | The agent returns two TOML plans. | The executor verifies the workflow and task file hashes, applies the override and preserves other defaults. Each revision includes prerequisites, phases, workflows, tasks, failure routes, prompt pins and limits. |
| RUN-02 | Control execution through the CLI, UI or an agent using the API. | Two tasks are ready. | The developer requests one task through any interface. | Only the selected task starts. |
| RUN-03 | Require developer approval for each workflow transition, including retries. | A review has finished with `OK` or `ERR`. | The developer has not approved the next step. | Neither a successor nor a retry starts automatically. |
| RUN-04 | Prevent execution until prerequisites pass. | Verification depends on a review that returned `ERR`. | The developer requests verification. | Verification does not run. |
| RUN-05 | Enforce the time limit for each attempt. | A task has a 60-second limit. | The task is still running at the limit. | The executor stops the attempt and records `ERR` with the timeout reason. |
| RUN-06 | Run checks through named mise tasks. | `backend/mise.toml` defines `verify` to check for a file. | `mise -C backend run verify` runs with the file missing. | The task returns `ERR` with the nonzero exit code and command output. |
| RUN-07 | Route findings across workflows and phases without adding dependency edges. | An integration check targets an earlier implementation task with `on_failure`. | The check fails and the developer approves a retry. | The implementation task receives the findings. After correction, affected checks run again in dependency order. |
| RUN-08 | Enforce `max_concurrent_tasks`. | Three independent tasks have approval and the limit is two. | Execution starts. | Two run in parallel. The third waits for a free slot. |
| RUN-09 | Preserve work between fresh agent sessions. | Two implementation branches use separate Git worktrees. | An agent retries a task. | A new Pi session sees the task’s previous changes and the failed check’s findings, not the previous conversation or the other branch’s changes. |
| RUN-10 | Enforce `max_attempts` per task and plan run. | A task has used all three attempts. | A failure transition targets it again. | The executor stops that branch and reports the limit. |
| RUN-11 | Provide a `plan/onboarding` workflow. | Backend and frontend use different tools. | The developer runs onboarding twice. | `agent-talk/stack.md` records both components. Each has a local `mise.toml` with one `verify` task. Unrelated settings are unchanged. |
| RUN-12 | Restrict command tasks to named mise tasks in the worktree. | The bundled policy is `approved_commands = ["mise"]`. | A project or plan requests `mix test` directly or `mise exec`. | The executor rejects the command before starting a process. |
| RUN-14 | Discover an existing project without changing it. | A non-Elixir project has a minimal discovery configuration but no product specification or feature plans. | The developer previews and approves one read-only discovery task through the CLI. | The CLI retrieves a recorded report with repository references, uncertainties and up to five questions. The agent runs no commands, changes no project files and stops before technical onboarding. |
| RUN-15 | Give each project an independent copy of the [starter kit](../docs/onboarding.md#keep-a-project-owned-starter-kit). | A project has its own prompts and a documentation directory other than `docs/`. | The developer adopts a versioned starter set, customizes one local prompt and later upgrades Agent Talk. | Tasks resolve the project’s pinned copies under `agent-talk/prompts/` and selected documentation paths. The upgrade preserves local changes, unrelated prompts and previous attempt evidence. |

### Agent input

| ID | Requirement | Given | When | Then |
| --- | --- | --- | --- | --- |
| RUN-13 | Assemble only the instructions and data requested by an agent task. | One task has a single file prompt. Another adds two prompts, files and named context. | The executor starts each attempt. | Each uses one fresh session. The first gets one instruction. The second gets both extra prompts in order, then its primary prompt, with data and the output contract separate. |

### Idea review

| ID | Requirement | Given | When | Then |
| --- | --- | --- | --- | --- |
| REV-01 | Review a Markdown idea against the criteria in the planned prompt version. | `docs/idea.md` omits who the product serves. | The agent applies a review prompt that requires an audience. | The review returns `ERR` and asks who the product serves. |
| REV-02 | Allow the developer to answer questions and repeat the review. | The first review asked about the audience. | The developer adds “solo developers” to the draft and approves a retry. | A new attempt reviews the revised text in the same workflow run. |
| REV-03 | Make the reviewed Markdown retrievable after a successful review. | The revised draft meets all review criteria. | The review returns `OK` and the developer approves it. | The developer can retrieve the Markdown associated with the successful attempt. |

### Execution history and evaluation

| ID | Requirement | Given | When | Then |
| --- | --- | --- | --- | --- |
| HIST-01 | Record the plan revision, workflow, task, worktree and `loop_count` for each attempt. | A check fails after the first implementation attempt. | The developer approves a correction. | The implementation attempts have counts 1 and 2 in the same plan run. The second links to the failed check. |
| HIST-02 | Preserve the exact evidence for each attempt independently of later edits. | The first review asked about the audience and the second accepted the revision. | The draft and prompt files change after the run. | Both original inputs, prompts, criteria, outputs and findings remain retrievable. |
| HIST-03 | Record file changes, tool calls, elapsed time and available token usage per attempt. | An agent reads one file, edits another and reports no token count. | The attempt finishes. | The record shows the calls, edit and elapsed time, with token usage marked unavailable rather than zero. |
| HIST-04 | Let the developer select comparable attempts and extract evaluation examples from history alone. | Two runs reviewed the same draft with different prompt versions, and a third task ran a command. | The developer selects the two reviews without access to external logs. | Each example contains its input, prompt version, criteria, output, result and feedback. The command is excluded. |
| HIST-05 | Store identical content once in SQLite. | Two attempts use the same prompt with different feedback. | The executor saves both attempts. | They share one prompt hash and have distinct input hashes. Both exact inputs remain retrievable. |

## Implementation constraints

Markdown prompts define behavior and acceptance criteria. TOML tasks define execution. A small Elixir executor runs agent tasks through the Pi CLI and command tasks through mise without a shell. The default model is `gpt-6.3-astra` and the default thinking level is `medium`. SQLite stores the structured history, including `OK` or `ERR` for each attempt. Optimization runs separately from execution.

## Open questions

- What makes a project Agent Talk-enabled, and where should the interfaces discover such projects?
- Is the reviewed Markdown the exact draft that passed, or a separate document produced by the agent? The [existing review prompt](../prompts/plan/review-idea-d8b1ae8f8517.md) prohibits rewriting the draft.
- Does starting the next task count as approval of the transition, or must the developer approve and start it separately?
- What makes two attempts comparable for GEPA: does the developer choose the criteria, or must Agent Talk enforce matching conditions?
