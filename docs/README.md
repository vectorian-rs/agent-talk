# Agent Talk

## The problem

Without a clear structure, the AI must guess what matters most. This reduces the quality of the implementation.

## The idea

A simple workflow with instrumentation makes it obvious where the work goes wrong. We can use these records to improve the workflow as the project develops.

## The solution

We divide the work into small tasks. Each task has one result and should take at most a few minutes. The agent uses only as much reasoning as the task needs.

We group tasks into workflows such as `develop`. Phases such as Plan and Build group related workflows.

## Project setup

Run the `onboarding` workflow in the Plan phase when you set up a project or change its stack. It records the [project stack](../agent-talk/stack.md) and defines mise tasks for each component.

The planner selects [workflows](concepts.md#workflow) for each feature. The executor resolves the tasks and assembles their inputs. Each feature has one plan and one pull request.

## Core concepts

Agent Talk uses the following concepts:

### Prompt

A prompt tells an agent what to do, how to do it and which acceptance criteria to apply. We use [precise context](../prompts/build/precise-context-ecd7395515b3.md) to improve our workflow.

### Task

A task is the smallest unit of work that Agent Talk can run and check separately. For each task, Agent Talk runs a command or gives a prompt to an agent.

### Execution Plan

An [execution plan](plans.md) selects workflows for one feature. The executor resolves the tasks and their settings. Dependencies determine which tasks can start. Failure transitions determine where to send findings.

## Spec

A specification (spec) describes what the system must do and how to check it. Functional requirements (FRs) describe behavior. Non-functional requirements (NFRs) set measurable constraints on that behavior.

- **FR:** The CLI lists enabled projects.
- **NFR:** For 100 enabled projects, the CLI returns the list within one second.

## Workflow

A workflow is a reusable **container** that groups tasks needed to achieve one result. For example, the frontend and backend can each use `develop` to implement, verify and review a change.

A workflow can contain execution loops. Each loop uses feedback from failed checks to repeat the relevant tasks until they pass or reach a limit.

## Phase

A phase is a **container** that groups related workflows by purpose. For example, the build phase groups frontend and backend workflows and their tasks.
