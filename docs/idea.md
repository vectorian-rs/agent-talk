# Agent Talk

Agent Talk orchestrates agents that develop and deploy software.

## Problem

Generating AI slop is easy. Complex workflows can stall development and hide where agents waste time.

## Desired outcome

Break work into small, atomic tasks that agents can complete reliably with low reasoning effort. Measure which engineering practices improve results.

## First version

Agent Talk helps solo developers orchestrate agentic work. The developer starts with a natural-language idea and uses a review prompt to give it structure.

The developer approves each workflow transition. Each workflow defines its own deliverable, from a Markdown artifact to a deployed system.

The first version succeeds when developers can list Agent Talk-enabled projects and track the current state of each task through the CLI, API, and UI. Execution history is sufficient for later optimization.

## Implementation

Markdown prompts define behavior. TOML tasks define execution. Workflows compose tasks. A planning agent expands a workflow into a plan with explicit dependencies, prompt versions, acceptance criteria, and time limits.

### Execution loop

A small Elixir executor runs the plan using the Codex CLI, commands, or human input. If verification or review fails, the workflow sends the findings back to implementation.

Each attempt records the input, output, tool calls, elapsed time, token usage when available, and an `OK` or `ERR` result.

### Optimization loop

Runs separately. It uses execution history to evaluate prompt changes for future plans. For example, which prompt helps agents pass verification more often on the first attempt?
