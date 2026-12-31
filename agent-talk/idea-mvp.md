# Agent Talk

## Problem

A solo developer moves results between agent sessions, decides what to run next and explains failures to the next agent. Work stops when the developer is unavailable. Even when a change to a prompt or tool appears to help, the developer may not know whether the agent did better or the task was easier.

## Desired outcome

The developer resolves open questions with an agent during working hours, approves work that can proceed unattended and returns to the next decision. Agent Talk runs project-defined workflows and records enough evidence to recover from failures and test which changes improve agent performance.

## First version

- **Configure a project.** Reuse tasks and workflows. Choose inputs, tools, guidance, checks and measurements for each project without changing Agent Talk.
- **Collaborate with an operator.** Start an interactive agent session to manage configured work or investigate an open question directly. A conversation does not require a workflow.
- **Approve work.** Inspect inputs, expected outputs, dependencies, permissions and limits. Approve one attempt or a larger execution plan.
- **Run unattended.** Pass selected outputs to dependent tasks. Run independent tasks up to the approved limit. Stop starting tasks on failure or when a decision is needed. Otherwise continue to completion.
- **Inspect and resume.** Use the browser or CLI directly, or ask the operator to use the local API. Route findings within or across workflows. Approve a correction in the same worktree, keep unrelated completed work and repeat affected checks.
- **Evaluate changes.** Compare verified outcomes against the exact inputs, prompt versions, tools, outputs, findings, file changes, elapsed time and available usage data for each attempt.

## What success looks like

### Recover overnight work

A check rejects a draft overnight. No dependent task starts. In the morning, the developer retrieves the exact draft and findings without external logs, approves a correction and sees the repeated check pass. Both attempts remain available. The developer decides whether to accept the draft.

### Test a change to tooling guidance

The developer repeats the same assignments with and without project guidance. The starting revision, model, effort, available tools and checks stay fixed. The developer can compare first-pass success, retries and time to pass verification, including which assignments never passed.

### Turn research into a workflow

The developer and operator investigate a recurring problem without creating a run. At the developer’s request, they define a reusable workflow and submit it for review in a pull request. Publishing the proposal does not start the workflow.

## Outside the first version

Automatic optimization is out of scope. The developer decides which changes to adopt.
