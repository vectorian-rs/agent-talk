# Agent Talk competitors by feature

“Runs coding agents” can mean turning a spec into tasks, dispatching work or measuring results. A team trying to explain a failed retry needs different evidence than a team trying to clear a review queue.

Start with **GSD Core** for the path from planning to a verified change. For the question “did different instructions improve results?”, compare **Harbor** instead. It treats an attempt as an evaluation trial, while Agent Talk records attempts during project work.

## Feature mind map

The same word, *retry*, can mean two different things. If a check rejects a patch, the agent needs feedback to **correct the work**. If the worker crashes, the runtime needs saved state to **recover progress**. A workflow may need both.

![Eight branches of agent workflows: work unit, dispatch, context, workspace, decision, correction, recovery and evidence.](competitors.svg)

[Open the full-size map](competitors.svg). Each branch shows three examples, not an exhaustive list. The tables below link to the sources for all 15 projects.

### Comparison labels

Use these labels to describe behavior, not to count features. For example, a fresh conversation resets agent context. A separate worktree separates file changes. Neither implies the other.

| Label | Question to ask |
| --- | --- |
| Work unit | What can a person assign, run or repeat? |
| Dispatch | Who starts the next unit, and what must happen first? |
| Context | Which instructions and prior results reach the agent? |
| Workspace | Which files or runtime does the unit share with other work? |
| Decision | Who or what decides whether the result is acceptable? |
| Correction | Who gets the failed check or review comment, and what changes next? |
| Recovery | After an interruption, which work resumes and which work repeats? |
| Evidence | What can a reviewer inspect after the next attempt? |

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
