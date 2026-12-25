# Agent Talk

## The problem

Without a clear structure, the AI must guess what matters most. This reduces the quality of its work and leads to subpar implementations.

## The idea

A lean instrumented workflow with visibility into where things go wrong and there is a clear way for improving the system together with the project development has the most potential to fix this problem.

## The solution

The solution is small atomic tasks executed with just enough thinking quickly (few mins tops), organized into workflows (like: implement-backend-feature) and phases (planning, building, etc.) with a small amount of code gluing it together.

## Core concepts

The following concepts are used

### Prompt

A prompt is a set of instructions that tells an agent what and how to do with acceptance criteria. We use [precise context](precise-context.md) to improve our workflow.

### Task

A task is the smallest unit of work that Agent Talk can run and check separately. It can be either a command or a prompt that the task actually executes.

### Eexcution Plan

Running a collection of tasks requires a structured input so the executor can make decisions what model to use, what thinking level and what can run parallel.

## Spec

A specification (spec) describes what the system must do and how to verify it. Functional requirements (FRs) describe behavior. Non-functional requirements (NFRs) set measurable constraints on that behavior.

- **FR:** The CLI lists enabled projects.
- **NFR:** For 100 enabled projects, the CLI returns the list within one second.

## Workflow (??)

## Phase (??)
