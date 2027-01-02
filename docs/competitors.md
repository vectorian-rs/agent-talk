# Agent Talk competitors by feature

“Runs coding agents” can mean turning a spec into tasks, dispatching work or measuring results. A team trying to explain a failed retry needs different evidence than a team trying to clear a review queue.

Start with **GSD Core** for the path from planning to a verified change. For the question “did different instructions improve results?”, compare **Harbor** instead. It treats an attempt as an evaluation trial, while Agent Talk records attempts during project work.

## Feature mind map

A test confirms that expired sign-in links no longer work. Would it catch a patch that also rejects valid links? Follow this example through eight decisions a team makes about agent work.

[![From top to bottom: define the login task and its context, choose when and where to run it, check both valid and expired links, then distinguish a rejected patch from an interrupted test.](competitors.svg)](competitors.svg)

[Open the full-size illustration](competitors.svg). Read each pair from left to right. The product examples show different ways to handle one part of the job. The tables below compare all 15 projects.

If a valid link fails, the agent needs the assertion to **correct the patch**. If the worker dies before reporting, first find out what ran and what survived. That’s **recovery**, even if both paths offer a retry.

## Agent Talk against the feature map

Agent Talk runs **one approved attempt at a time in a worktree**. It can send a rejected change back for correction. It does not resume a crashed agent halfway through its task.

![Agent Talk feature coverage: 17 implemented, 13 partial and 3 absent. Each tile corresponds to a row below.](feature-coverage.svg)

[Open the coverage map](feature-coverage.svg). Agent Talk defines the work and records the result. The developer still supplies the workspace, approves each attempt and decides whether a change improved delivery.

### Why two failures need different responses

In this project’s `develop` workflow, a failed test and a lost worker can both send verification back to implementation. Before approving a correction, check whether the test actually reported a defect.

![A completed check gives the agent findings to correct. An interrupted worker leaves the result uncertain, so inspect the worktree before retrying.](verification-outcomes.svg)

[Open the two failure paths](verification-outcomes.svg). The example illustrates the configured route, not a measured run. If a server restart interrupts work, the [polling contract](../agent-talk/design/mvp/local-api.md#poll-an-approved-task) explains how the server marks unfinished submissions without replaying them.

### Coverage by feature

These ratings describe the current supervised browser and local API, not reliability or product maturity. Each feature counts once.

- **Implemented (17):** the executor or a configured workflow performs the named behavior.
- **Partial (13):** only part of the feature is available, or a developer must supply a missing step.
- **Absent (3):** the current executor does not provide event-triggered launches, sandboxing or event replay.

| Feature | Coverage | What Agent Talk does today | Example or limit |
| --- | --- | --- | --- |
| **1. Work unit** |  | **What are we doing?** | [Definitions](concepts.md#definition-and-execution) |
| Specifications and requirements | Implemented | Includes the goal and acceptance criteria in agent input. | The project supplies the spec and criteria. |
| Plans, phases and tasks | Implemented | Resolves a TOML plan into workflow instances and tasks. | Phases group work for display, not scheduling. |
| Workflows and steps | Implemented | Follows ordered tasks and configured failure routes. | This project defines `develop` as implement → verify → review. |
| Attempts and trials | Implemented | Records each task execution as a separate attempt. | A retry belongs to the same run, not a new experimental trial. |
| **2. Dispatch** |  | **When and how does work start?** | [Eligibility](../lib/agent_talk/attempt.ex) and [run order](../lib/agent_talk/runs.ex) |
| Dependencies and scheduling | Partial | Checks blockers, prerequisites and the next eligible task. | Eligibility does not start execution. |
| Event-driven execution | Absent | A verdict determines which task to offer next. | No unattended launch from a webhook or queue. |
| Parallelism and concurrency | Partial | Rejects a second execution in a busy worktree. | The browser follows one ordered workflow, not parallel waves. |
| Human approval | Implemented | Requires approval for each attempt, including commands and retries. | A changed preview requires a fresh review. |
| **3. Context** |  | **What does the agent know?** | [Input assembly](../lib/agent_talk/input.ex) |
| Prompt composition | Implemented | Combines additional prompts and the primary prompt in order. | One Markdown input goes to one fresh Pi session. |
| Context selection | Implemented | Includes selected files or ranges and the declared write scope. | Selecting context does not grant tool access. |
| Agent handoffs | Partial | Can pass prior findings and diffs through the `evidence` selection. | The next agent does not inherit the conversation. |
| Previous results and feedback | Implemented | Supplies failure findings to the correction task. | Optional `previous-output` adds that task’s last output in this run. |
| **4. Workspace** |  | **Where does work happen?** | [Pi launch](../lib/agent_talk/harness/pi.ex) and [scope checks](../lib/agent_talk/attempt.ex) |
| Git branches and worktrees | Partial | Continues a run in its original worktree. | The developer supplies the checkout, not a new branch per attempt. |
| Sandboxes | Absent | Runs locally and checks agent file changes afterward. | Rejecting out-of-scope changes does not prevent or undo them. |
| Execution environments | Partial | Runs Pi or an approved named mise task. | Both use the project environment. |
| Resource isolation | Partial | Applies timeouts and restricts tools for read-only Pi tasks. | These controls are not CPU or memory quotas. |
| **5. Decision** |  | **Is the result acceptable?** | [Project tasks](../agent-talk/workflows/tasks-c657bdb5d54e.toml) |
| Automated verification | Implemented | Records the result of an approved check. | This project’s `verify` task runs the named mise check. |
| Human review | Partial | Shows the preview and attempt evidence for inspection. | Permission to run is not acceptance of the result. |
| Agent review | Implemented | Runs a configured review prompt as an agent task. | In `develop`, code review follows verification. |
| Verdicts and rewards | Partial | Routes completed attempts by `OK` or `ERR`. | A verdict is not a numeric reward. |
| **6. Correction** |  | **How does rejected work improve?** | [Project routes](../agent-talk/workflows/workflows-e966fbbd5a0c.toml) |
| Feedback routing | Implemented | Offers the configured correction task with findings. | Verification and review failures return to implementation in `develop`. |
| Replanning | Partial | Can route failed plan review back to plan generation. | This revises a draft, not the active run’s approved plan. |
| Corrective retries | Implemented | Offers another attempt up to the task limit. | The original failure stays linked to the retry. |
| Reverification | Implemented | Continues in order after a successful correction. | A corrected implementation goes through verification again before review. |
| **7. Recovery** |  | **What survives interruption?** | [Stored progress](../lib/agent_talk/history.ex) and [continuation](../lib/agent_talk/runs.ex) |
| Durable execution | Partial | Keeps accepted attempts available for polling by UUID across server restarts. | Polling reads the existing attempt; it does not restart the task. |
| Checkpoints | Partial | Saves the plan snapshot and attempt evidence. | Neither restores a live process or the worktree contents. |
| Event replay | Absent | After restart, marks unfinished submissions interrupted (`ERR`) when the worktree lock is free. | The server does not replay those submissions. |
| Failure retries | Partial | A recorded `ERR` can offer a configured retry or stop the workflow. | A retry needs new approval and gets a new attempt ID. |
| **8. Evidence** |  | **What actually happened?** | [History](../lib/agent_talk/history.ex), [Pi measurements](../lib/agent_talk/harness/pi/protocol.ex) and [evaluation](evaluation.md) |
| Execution history | Implemented | Stores runs and attempts in SQLite. | A retry does not overwrite the failed attempt. |
| Inputs and outputs | Implemented | Retains assembled agent input, feedback and available results. | Compare what each agent received with what it returned. |
| Logs and traces | Implemented | Captures command output and available Pi traces and diffs. | A trace is evidence, not a replay mechanism. |
| Performance measurements | Implemented | Records elapsed time and available tool, token and cost data. | Missing usage is unknown, not zero. |
| Evaluation and comparison | Partial | Provides records for comparing attempts. | A developer designs the comparison and separates first passes from corrections. |

## Where the tools overlap

Each row describes one documented path, not every mode. Product links pin the sources. Symphony is a draft specification. **Unknown** means the cited source does not settle the question, not that the feature is missing.

| Product | Work unit | Dispatch | Context | Workspace |
| --- | --- | --- | --- | --- |
| [Agent Talk](concepts.md) | Task attempt | Browser asks for approval per attempt in one ordered workflow | Fresh agent session with selected inputs, optionally the previous output | Retry reuses the worktree |
| [GSD Core](https://github.com/open-gsd/gsd-core/blob/50f139fe4bb7a1568933830eefe8b51a7b75cb2c/README.md) | Plan within a milestone phase | Executors run plans in parallel waves | Fresh context per executor | Unknown |
| [GitHub Spec Kit](https://github.com/github/spec-kit/blob/571736d35db0f0611f2faf90bc0703f2eb632670/README.md) | Feature broken into tasks | Developer invokes each step after review | Project principles, feature spec and plan | Unknown |
| [OpenAI Symphony](https://github.com/openai/symphony/blob/be10a1b79df723d6d7612b5651c8522704dafb2e/SPEC.md) | Tracker issue | Service polls for eligible issues | Repository workflow prompt with issue details | Per issue |
| [Orchestrator.inc](https://github.com/OrchestratorInc/agent-orchestrator/blob/0c725ff94ce46afe10ced45e41a9569b4d5eb96c/README.md) | Worker task | Main agent splits work and starts workers | Unknown | Branch and worktree per task |
| [Vibe Kanban](https://github.com/BloopAI/vibe-kanban/blob/09576b3e6589abe3ee11d090fc1abd506bc39272/README.md) | Board issue | Developer creates a workspace | Inline review comments reach the agent | Branch, terminal and dev server per workspace |
| [Paseo](https://github.com/getpaseo/paseo/blob/2336ddad4e7aef0c21d727e698ccf48deb291c78/README.md) | Task in a workspace | Developer or agent starts other agents | Handoff transfers the task and context across providers | Optional Git worktree per task |
| [Harbor](https://github.com/harbor-framework/harbor/blob/47efc985451cfd9f2a8708ad6162c3f999cecc41/docs-mintlify/core-concepts/index.mdx) | Trial of one agent on one task | Job launches trials in parallel | Task instructions | Sandbox defined by the task |

### What happens when work needs another pass?

| Product | Decision | Correction or recovery | Evidence to inspect |
| --- | --- | --- | --- |
| Agent Talk | Task verdict determines the workflow route | Send findings back, retry or stop; another attempt needs approval | Both attempts’ inputs, outputs, verdicts and timing |
| GSD Core | Walk through the built feature before shipping | Diagnose and fix within the phase | Phase archive; per-attempt history unknown |
| GitHub Spec Kit | Developer reviews steps; convergence check evaluates implementation | Repeat implementation and convergence | Spec, plan and tasks; per-attempt history unknown |
| OpenAI Symphony | Tracker state controls scheduling, not code acceptance | Back off and retry transient failures | Operational logs; acceptance evidence unknown |
| Orchestrator.inc | CI checks and PR review | Route failures and comments to the branch owner | PR checks and review comments |
| Vibe Kanban | Developer reviews the diff and app preview | Send inline feedback to the agent | Diff and comments; earlier attempt snapshots unknown |
| Paseo | Developer reviews changes before merging | Send a message to the working agent or hand off to another | Diff and PR; per-attempt history unknown |
| Harbor | Verifier assigns a reward | Unknown | Trial reward and agent action history |

## Durable execution: what survives an interruption?

A worker crashes after generating a patch but before verification. Can another worker continue without generating the patch again?

Compare these runtimes on **work unit**, **recovery** and **evidence**. Agent Talk [records separate attempts](concepts.md#attempt) and requires approval for another attempt. Those records alone don’t establish that a worker can resume midway through a task.

| Product | Work unit | Recovery | Evidence to inspect |
| --- | --- | --- | --- |
| [Restate](https://github.com/restatedev/restate/blob/04914aede5427db099ccb8adbad7601b5c077e5c/README.md) | Agent or service invocation | Retry the invocation without repeating recorded steps | Invocation state and traces between handlers |
| [Inngest](https://github.com/inngest/inngest/blob/3a78027130fcbbae10912fefe67e229709cd474c/README.md) | Event-triggered function with steps | Retry failed steps using stored run state | Triggering events, step outputs and errors, run history |
| [Temporal](https://github.com/temporalio/documentation/blob/97e95f8ad64a376fe170a08a38f7f3ebab699354/docs/encyclopedia/event-history/event-history.mdx) | Workflow execution | A worker replays workflow code against recorded events to rebuild state after a crash | Event history, including activity and timer events |
| [DBOS](https://github.com/dbos-inc/dbos-transact-py/blob/92efdb3172cfb81fc9c83e313e062642dda1b11a/README.md) | Workflow and steps in application code | Resume from checkpoints in Postgres | Workflow and step checkpoints |
| [Hatchet](https://github.com/hatchet-dev/hatchet/blob/68e5b9e4d087c11985bddfa13291988cc96a3962/README.md) | Queued task or workflow | Automatically retry failed tasks | Logs and execution history within the retention period |
| [Trigger.dev](https://github.com/triggerdotdev/trigger.dev/blob/33ff850594f22d5bb0303c45cc9a5be500c6e039/README.md) | Long-running TypeScript task or AI workflow | Retry failed task runs | Per-run traces and logs |
| [LangGraph](https://github.com/langchain-ai/langgraph/blob/b6a2199f0176d8bf6fca9cda604f6a9ef47ba3de/README.md) | Stateful agent graph | Resume from persisted graph state | Agent state a human can inspect and edit |

For the patch example, check whether the runtime saved the patch itself, a reference to it or only a completion event. Then check whether the next worker can access the same files. A successful retry alone answers neither question.

## A comparison to run next

Can a reviewer tell **what changed between a failure and a pass**? Start with Agent Talk and GSD Core. Give each the same small feature and a check that exposes a missing edge case. Keep the revision, model, tools and check fixed.

For each failure, ask a reviewer to find the original input, failed check, feedback, revised input and second verdict. Record which items the tool kept and which the reviewer had to reconstruct. If the first attempt passes, there is no retry to inspect.

That exercise tests whether the record explains a retry. It cannot show that feedback caused a pass. To test that claim, compare [separate runs with and without the guidance](../README.md) from the same starting state. No products were run for this map.
