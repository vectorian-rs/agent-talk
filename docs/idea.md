# Agent Talk

Agent Talk orchestrates agents that develop and deploy software. It records what agents do, how long each task takes, and whether it succeeds. This helps identify where agents lose time and which engineering practices improve results.

## Problem

Churning out AI slop is not an option. But overly complex workflows can stall development as agents repeat work and run unnecessary checks.

## Desired outcome

Break work into small, atomic tasks with clear instructions and measurable outcomes. Use immediate feedback to fix the current implementation. Use execution history to improve future workflows.

## Implementation

### Execution loop

The workflow defines how to respond to feedback. The plan fixes the instructions, prompt versions, and execution limits for the run. If a test fails, the workflow sends the failure details back to the agent for a fix, then reruns the test.

### Optimization loop

The optimization loop runs independently of active plans. It evaluates changes to prompts, workflows, models, or context selection. For example, it can compare two prompt versions on similar tasks and measure how often the resulting code passes all tests on the first attempt.
