# Agent Talk

Agent Talk helps developers see how coding agents complete work, where they lose time, and which engineering practices improve results. It separates the work of completing a task from the work of improving how agents perform future tasks.

## Problem

A passing build does not tell you how many attempts it took. It does not show how long an agent waited for feedback or how much time a reviewer spent correcting the work.

When the same failure recurs across tasks, developers need to know what those attempts had in common. Without a record of the instructions, context, and checks, it is difficult to tell whether a change helped.

## Motivation

A flame chart shows where a program spends its time. Developers need similar visibility into the work of coding agents. For example, a timeline can show whether a slow change spent most of its time in implementation, repeated verification, or review.

## Desired outcome

A developer can follow a requirement from the spec to the tasks in the plan. For each task, the developer can inspect every attempt, see why it passed or failed, and identify the evidence that supports the decision.

The developer can then compare similar work across runs. A faster implementation is useful only if it still meets the requirements and does not shift more work to reviewers.

## Execution loop

The execution loop completes the current work. The workflow defines how to respond to feedback. The plan fixes the instructions, prompt versions, and limits for the run.

For example, a development workflow returns failed checks and review findings to implementation. Each correction must pass verification again.

```mermaid
flowchart TD
    A[Implement] --> B{Verification passed?}
    B -->|Yes| C{Review accepted?}
    B -->|No| D{Retry allowed?}
    C -->|No| D
    D -->|Yes| A
    D -->|No| E[Stop for inspection]
    C -->|Yes| F[Complete]
```

Not every failure calls for a retry. A rejected plan can return for revision. A failed smoke test can trigger a rollback. If the plan defines no response to a failure, execution stops for inspection.

## Optimization loop

The optimization loop improves how agents perform future work. It runs separately from active plans. It can evaluate a change to a prompt, workflow, model, or context selection.

For example, repeated review findings might show that agents overlook empty inputs. A developer can propose a prompt change and test it on cases that were not used to write the change.

```mermaid
flowchart TD
    A[Inspect execution records] --> B[Propose one change]
    B --> C[Compare with the current version on unseen cases]
    C --> D{Independent evaluation}
    D -->|Refine| B
    D -->|Regression or insufficient evidence| E[Keep the current version]
    D -->|Improvement| F{Owner approves?}
    F -->|No| E
    F -->|Yes| G[Make the new version available to future plans]
```

Use the same requirements and independent checks for both versions. Compare correctness, reliability, total delivery time, cost, and review effort. Report trade-offs. Do not accept a faster result that fails a required check.

## Separation of responsibilities

Execution records connect the two loops. Each attempt records the revision, task, workflow and prompt versions, model settings, and selected context. It also records the outcome, evidence, duration, and cost. Mark unavailable measurements as unknown.

| | Execution loop | Optimization loop |
| --- | --- | --- |
| Objective | Complete the current work. | Improve future work. |
| Feedback | Verification results and review findings | Evidence from multiple runs |
| Timing | During a plan | Independently, as needed |
| Output | Completed work or a recorded reason for stopping | A proposed change and the evidence for or against it |

The executor runs tasks and records what happened. It does not propose or approve changes to engineering practices. GEPA is an optional tool for prompt optimization.

## Constraints

- Run the orchestrator on one machine. Keep execution records local.
- Require no external infrastructure for orchestration.
- Limit automated attempts by time and count. Let a person stop a run.
- Do not let a task change its own instructions, acceptance criteria, or verification rules.
- Keep execution useful without an optimizer.
