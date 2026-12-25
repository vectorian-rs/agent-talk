# Agent Talk MVP specification

## Purpose and scope

When an agentic workflow stalls, a solo developer needs to know which tasks took repeated attempts, why they failed and which prompts they used. Without that history, the developer cannot tell whether a prompt change helped. Agent Talk must preserve enough evidence to compare attempts and prepare evaluation examples for GEPA without consulting external logs.

The [MVP idea](idea-mvp.md) defines idea review as the minimum end-to-end workflow. The primary deliverable is the execution history. Demonstrating software implementation or deployment, running a GEPA search and proving an improvement are out of scope. The developer chooses what to optimize after inspecting the evidence.

## Terms

A **workflow** groups reusable tasks. A **plan** specifies the tasks to execute and their constraints. A **workflow run** is one execution of the workflow. An **attempt** is one execution of a task within that run. Retrying a task creates another attempt in the same run.

## Requirements and acceptance scenarios

### Project and task visibility

Run each scenario in this section through the CLI, API and UI independently.

| ID | Requirement | Given | When | Then |
| --- | --- | --- | --- | --- |
| VIS-01 | List Agent Talk-enabled projects. | Projects A and B are enabled; C is not. | The developer lists projects. | The list contains A and B only. |
| VIS-02 | Show the current state of every task in a project. | A review returned `ERR` and a dependent task has not started. | The developer inspects the project. | The review shows the failed result and the dependent task shows that it cannot start. |

### Planning and execution

| ID | Requirement | Given | When | Then |
| --- | --- | --- | --- | --- |
| RUN-01 | Expand a workflow into a plan with explicit dependencies, prompt versions and time limits. | A workflow requires review before verification. | The planning agent creates the plan. | Verification depends on review, the review identifies its prompt version and both tasks have time limits. |
| RUN-02 | Let the developer advance one task at a time through either the CLI or UI. | Two tasks are ready. | The developer starts one task through either interface. | Only the selected task starts. |
| RUN-03 | Require developer approval for each workflow transition, including retries. | A review has finished with `OK` or `ERR`. | The developer has not approved the next step. | Neither a successor nor a retry starts automatically. |
| RUN-04 | Prevent execution until prerequisites pass. | Verification depends on a review that returned `ERR`. | The developer requests verification. | Verification does not run. |
| RUN-05 | Enforce the time limit for each attempt. | A task has a 60-second limit. | The task is still running at the limit. | The executor stops the attempt and records `ERR` with the timeout reason. |
| RUN-06 | Support separate local commands to verify measurable conditions. | A verification task checks whether a required file exists. | The command runs with the file missing and exits nonzero. | The task returns `ERR` with the command output. |
| RUN-07 | Return failed review or verification findings to the task responsible for corrections. | A check reports a missing file in a workflow with an implementation task. | The developer approves another implementation attempt. | The attempt receives the missing-file finding. |

### Idea review

| ID | Requirement | Given | When | Then |
| --- | --- | --- | --- | --- |
| REV-01 | Review a Markdown idea against the criteria in the planned prompt version. | `docs/idea.md` omits who the product serves. | The agent applies a review prompt that requires an audience. | The review returns `ERR` and asks who the product serves. |
| REV-02 | Allow the developer to answer questions and repeat the review. | The first review asked about the audience. | The developer adds “solo developers” to the draft and approves a retry. | A new attempt reviews the revised text in the same workflow run. |
| REV-03 | Make the reviewed Markdown retrievable after a successful review. | The revised draft meets all review criteria. | The review returns `OK` and the developer approves it. | The developer can retrieve the Markdown associated with the successful attempt. |

### Execution history and evaluation

| ID | Requirement | Given | When | Then |
| --- | --- | --- | --- | --- |
| HIST-01 | Record every attempt against its project, workflow run, task and applicable prompt version. | A review fails and its retry passes. | The developer inspects the run. | Two distinct attempts identify the same project, run and task, each with its prompt version and result. |
| HIST-02 | Preserve the exact evidence for each attempt independently of later edits. | The first review asked about the audience and the second accepted the revision. | The draft and prompt files change after the run. | Both original inputs, prompts, criteria, outputs and findings remain retrievable. |
| HIST-03 | Record file changes, tool calls, elapsed time and available token usage per attempt. | An agent reads one file, edits another and reports no token count. | The attempt finishes. | The record shows the calls, edit and elapsed time, with token usage marked unavailable rather than zero. |
| HIST-04 | Let the developer select comparable attempts and extract evaluation examples from history alone. | Two runs reviewed the same draft with different prompt versions, and a third task ran a command. | The developer selects the two reviews without access to external logs. | Each example contains its input, prompt version, criteria, output, result and feedback. The command is excluded. |

## Implementation constraints

Markdown prompts define behavior and acceptance criteria. TOML tasks define execution. A small Elixir executor runs agent tasks through the Pi CLI and local commands directly. The default model is `gpt-6.3-astra` and the default thinking level is `medium`. SQLite stores the structured history, including `OK` or `ERR` for each attempt. Optimization runs separately from execution.

## Open questions

- What makes a project Agent Talk-enabled, and where should the interfaces discover such projects?
- Is the reviewed Markdown the exact draft that passed, or a separate document produced by the agent? The [existing review prompt](../prompts/plan/review-idea-d8b1ae8f8517.md) prohibits rewriting the draft.
- Does starting the next task count as approval of the transition, or must the developer approve and start it separately?
- What makes two attempts comparable for GEPA: does the developer choose the criteria, or must Agent Talk enforce matching conditions?
