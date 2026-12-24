# Planning

Planning turns an idea into a spec and a plan. The planning agent selects the project's [workflows](concepts.md#workflow) and uses them to write the tasks. The plan reviewer checks the tasks against the spec and the workflows.

## Idea

- Describe the problem.
- Identify who has the problem.
- Explain why the problem matters.
- State the known constraints.
- Keep assumptions separate from facts.
- Leave the implementation decisions open.

> When a project slows down, I want to see what each agent does and where the time goes.

## Spec

Describe the behavior of each feature. Give each requirement a unique ID within the spec. Use WHEN and THEN to describe the expected result.

Define project-wide constraints once. For example, Agent Talk runs on one node. It keeps the orchestration data on that node. It needs no external infrastructure.

### Example: `spec-timeline.md`

```markdown
# Agent timeline

Show the activity of the agents over time.

## Current activity

### FR-01: Current task

WHEN an agent starts a task,
THEN the dashboard shows the agent and its current task.

## Task history

### FR-02: Task duration

WHEN an agent completes a task in five seconds,
THEN the timeline shows a five-second interval from the start of the task.

### NFR-01: Update latency

WHEN ten agents run and a task changes,
THEN the timeline shows the change within 100 ms after the event arrives.
```

## Plan

Use the [effective configuration](concepts.md#configuration) to select a workflow for each part of the work. State one measurable goal for each workflow. Keep unrelated work, such as a general cleanup, in a separate workflow.

### Project conventions

Check the repository instructions during onboarding. Use `mise tasks ls` to find the operations the project exposes. Check the command and its working directory before you put it in the plan. Use the root task if the root `mise.toml` already includes the component tasks.

### Task selection

1. Read the selected workflow's `tasks` array in order.
2. Give each task a unique ID in the plan.
3. Set the executor and the effective limits for each automated task.
4. State the goal and scope of each task.
5. Write the acceptance criteria in the task. Keep the requirement IDs for traceability.
6. Select the [file references](concepts.md#file-selection) the task needs.
7. Declare the [writable paths](concepts.md#write-ownership) separately.
8. Convert the selected prompt paths to content IDs for each agent task.
9. Convert the task order and failure targets to plan task IDs.
10. Record the workflow hash and the original task name.

### Example: `plan-timeline.toml`

This table summarizes the backend tasks for the timeline. It uses the [backend feature workflow](concepts.md#workflow). The frontend tasks for the two views are outside this excerpt.

| ID | Task | Executor | Depends on | On failure |
| --- | --- | --- | --- | --- |
| T1 | Add unit tests and implement task events for both views. | Agent | — | Stop |
| T2 | Run `mise run backend:verify`. | Command | T1 | T1 |
| T3 | Review the change for simplicity. | Agent | T2 | T1 |

T1 supports FR-01 and FR-02. Its tests must detect an incorrect agent ID, start time, or duration. Only T1 can change the implementation and test files. T2 and T3 use `write_paths = []`.

The backend change passes when T2 exits with status 0 and T3 reports no unresolved simplicity findings. A separate check must measure the 100 ms target in NFR-01 across the complete system.

### Retry example

T1 writes a failing test and repairs the code in one session. If T2 fails, the orchestrator starts a fresh T1 session with the failure report and current changes. T2 runs again before T3. If T3 rejects the change, T1 gets the review findings instead.

The loop ends successfully when T3 accepts the change. A failure without a transition, a timeout, or an exhausted attempt limit stops the loop for inspection. See [limits and exit conditions](concepts.md#limits-and-exit-conditions).

### Plan review

Compare the plan with the spec and the selected workflows in Git.

- Check that the tasks cover every requirement.
- Check that each task has enough context to meet its acceptance criteria.
- Check the prompt IDs, file paths, and commands against the repository.
- Check that the dependencies contain no cycles.
- Check that tasks with overlapping write paths run in sequence.
- Check that no task can change the rules that govern its own execution.
- Check that each retry loop has a success condition and an attempt limit.
- Check that the plan keeps all mandatory reviews and approvals.

## Handoff to Building

Give the orchestrator the plan. The orchestrator uses the [task definitions](concepts.md#task) to run the work. It resolves the selected prompts and files. It does not need the spec, the workflow definitions, or the planning transcript.
