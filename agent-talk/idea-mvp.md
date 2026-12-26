# Agent Talk

Agent Talk coordinates development workflows and records each task attempt. Developers use this evidence to improve how they work on each project.

## Problem

When an agentic workflow stalls, a solo developer needs to know which tasks took repeated attempts, why they failed, and which prompts were used. Without that history, it is hard to tell whether a prompt change actually helped.

## Desired outcome

Break work into small, atomic tasks that agents can complete reliably with low reasoning effort. Measure which engineering practices improve results.

## First version

One feature has one execution plan and one pull request. The project groups tasks into workflows and workflows into phases.

For example, a project can use Plan, Build and Deploy to take an idea through design, implementation and deployment. The executor runs the same way for any set of phases.

### Success criteria

- Before running anything, a developer can inspect the current project’s configured phases, workflows and tasks in the terminal or on one web page.
- A developer can list enabled projects and inspect task status through the CLI, API and UI. The UI shows progress by phase and workflow.
- Independent tasks run in parallel up to a fixed limit. A failed check can return work to a task in another workflow or phase.
- After an idea fails review and then passes, the developer can retrieve the reviewed Markdown and inspect both attempts in SQLite, including the original findings and the revised input.
- The developer can prepare evaluation examples for GEPA from those records without reconstructing the run from external logs.

## Implementation

Markdown prompts define behavior. TOML tasks define execution. Workflows compose tasks. Onboarding records the [project stack](stack.md) and defines mise tasks for each component. The planner selects workflows for each feature. The executor resolves the task definitions, dependencies, prompt versions and limits. It assembles only the requested instructions and context.

### Execution loop

The developer controls execution through the CLI or UI. An agent can also use the API on the developer’s behalf.

The executor runs named mise tasks or starts a fresh Pi session. On an approved retry, Pi receives the findings and resumes work in the same Git worktree.

SQLite links each attempt to its project, workflow run, task, and prompt version when applicable. It retains the exact prompts and their criteria, input, output, file changes, review or verification feedback, tool calls, elapsed time, token usage when available, and an `OK` or `ERR` result. Retries preserve earlier attempts.

### Optimization loop

Optimization runs separately from execution. The developer inspects execution history to decide what to optimize, starting with prompts. Idea review is the minimum workflow to instrument, not a predetermined optimization target.

The first version must support selecting comparable attempts from SQLite and extracting their inputs, prompt versions, outputs, evaluation criteria, results, and feedback for GEPA. Once enough examples exist, GEPA can propose prompt changes and evaluate them against a baseline. Running that search or demonstrating an improvement is not a first-version requirement.

See [Concepts](../docs/concepts.md) for the execution model.
