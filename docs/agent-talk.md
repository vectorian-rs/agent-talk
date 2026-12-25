# Agent Talk

Agent Talk is an instrumentation and optimization system for agentic work, with orchestration as its data collection mechanism.

## Problem

When an agentic workflow stalls, a solo developer needs to know which tasks needed retries, why they failed, and which prompts were used. Without that history, it is hard to tell whether a prompt change actually helped.

## Desired outcome

Break work into small, atomic tasks that agents can complete reliably with low reasoning effort. Measure which engineering practices improve results.

## First version

The primary deliverable is a SQLite database of structured execution history that serves as the data source for GEPA.

The minimum end-to-end workflow is idea review. A solo developer submits a natural-language idea. An agent applies a versioned review prompt and returns either a reviewed Markdown idea or questions about missing information. The developer answers the questions and repeats the review until the idea passes. The developer approves each workflow transition.

Other workflows define their own deliverables. Implementing and deploying software are not required to demonstrate the first version.

### Success criteria

- Through each of the CLI, API, and UI, a developer can list Agent Talk-enabled projects and inspect the current state of each task.
- After an idea fails review and then passes, the developer can retrieve the reviewed Markdown and inspect both executions in SQLite, including the original findings and the revised input.
- The developer can prepare evaluation examples for GEPA from those records without reconstructing the run from external logs.

## Implementation

Markdown prompts define behavior. TOML tasks define execution. A planning agent creates an execution plan from reusable workflow templates, specifying tasks, dependencies, prompt versions and time limits for each instance. Prompts state the acceptance criteria. Separate commands can verify measurable conditions.

### Execution loop

The developer writes an idea, such as [the MVP idea](../agent-talk/idea-mvp.md), then advances one task at a time through the Agent Talk CLI or UI. The executor runs an agent or a local command. If verification or review fails, the workflow sends the findings back to implementation.

SQLite links each execution to its project, workflow, task and prompt version when applicable. It retains the exact prompts and their criteria, input, output, file changes, review or verification feedback, tool calls, elapsed time, token usage when available, and an `OK` or `ERR` result. Retries preserve earlier results.

### Optimization loop

Optimization runs separately from execution. The developer inspects execution history to decide what to optimize, starting with prompts. Idea review is the minimum workflow to instrument, not a predetermined optimization target.

The first version must support selecting comparable executions from SQLite and extracting their inputs, prompt versions, outputs, evaluation criteria, results, and feedback for GEPA. Once enough examples exist, GEPA can propose prompt changes and evaluate them against a baseline. Running that search or demonstrating an improvement is not a first-version requirement.

See [Concepts](concepts.md), [Instrumentation](instrumentation.md) and [GEPA](gepa.md).
