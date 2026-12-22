# Planning: Idea → Spec → Plan

Agent Talk has three phases: **Planning → Building → Deploying**. Planning turns an idea into a spec and a plan. The plan tells the next agent what to build. The spec defines how to check the result.

| Step | Question                                |
| ---- | --------------------------------------- |
| Idea | What problem do you need to solve? Why? |
| Spec | What conditions must the feature meet?  |
| Plan | How do you build and check the feature? |

An idea can be one sentence. A spec can contain one requirement. A plan can contain one task. Add details only to make the meaning clear.

## Three concepts

| Concept     | Question | Definition                                             |
| ----------- | -------- | ------------------------------------------------------ |
| Feature     | Why?     | A capability you want to deliver.                      |
| Requirement | What?    | An observable condition that the feature must satisfy. |
| Task        | How?     | A single unit of work you can check independently.     |

Each requirement is either functional (FR) or non-functional (NFR).

### Ownership is a tree

A feature owns both its requirements and its tasks. The spec lists the requirements. The plan lists the tasks.

```text
Feature: Agent timeline
├── Requirements (Spec)
│   ├── FR-01
│   ├── FR-02
│   └── NFR-01
└── Tasks (Plan)
    ├── T1
    ├── T2
    ├── T3
    └── T4
```

### Traceability is a graph

A task can address several requirements. Several tasks can address the same requirement.

```text
FR-01  ─── T1, T2
FR-02  ─── T1, T3
NFR-01 ─── T4
```

Write each applicable requirement ID only once per task. Find all the tasks for a requirement by looking for its ID in the plan.

T1 collects the activity data for both views. The graph shows T1 for two requirements. The plan contains T1 only once.

## Idea

1. Describe the problem.
2. Identify the people who have the problem.
3. Explain why the problem matters.
4. State the known constraints.
5. Identify the assumptions separately.
6. Leave the implementation decisions open.

> When a project delivery slows down, I want to see what each agent does. This helps me see where the agents spend their time.

## Spec

The spec states what the feature must do. It does not specify how to build the feature.

**Functional requirements** describe the behavior of the feature. **Non-functional requirements** specify the quality targets and constraints.

Give each requirement an ID. Write its acceptance criteria as WHEN/THEN scenarios. Refer to the ID in the plan instead of copying the scenarios.

### Example: `spec-timeline.md`

```markdown
# Feature: Agent timeline

Show the activity of the agents over time.

## Requirements

| ID     | Requirement                                                                       |
| ------ | --------------------------------------------------------------------------------- |
| FR-01  | Show the running agents and their current tasks.                                  |
| FR-02  | Show the start time and duration of each task.                                    |
| NFR-01 | When ten agents run, show each task change within 100 ms after the event arrives. |
```

A WHEN/THEN scenario shows the expected behavior. This example applies to FR-02:

> **WHEN** an agent completes a task in five seconds, **THEN** the timeline shows a five-second interval from the start of the task.

**Project-wide invariants** are constraints that apply to every spec. Define these constraints once. Include only the requirements specific to the feature in each spec.

Agent Talk runs on one node. It keeps the orchestration data on that node. It needs no external infrastructure.

## Implementation plan

Divide the work into tasks that you can check independently. Give the requirement IDs for each task. Identify the tasks that must finish before each task can start.

### Example: Agent timeline

This table summarizes the [TOML tasks](concepts.md#context-assembly).

| ID  | Description             | Requirements | Depends on |
| --- | ----------------------- | ------------ | ---------- |
| T1  | Collect agent activity. | FR-01, FR-02 | —          |
| T2  | Display running agents. | FR-01        | T1         |
| T3  | Display task intervals. | FR-02        | T1         |
| T4  | Check update latency.   | NFR-01       | T2, T3     |

The plan shows the dependencies between tasks. The orchestrator assigns the tasks to the agents. It decides which tasks run in parallel. It also decides when to try a task again.

## Handoff to Building

The planning agent gives the spec and the plan to the orchestrator. The orchestrator [assembles the context](concepts.md#context-assembly) for each task. The building agent gets one task and its context, including the [acceptance criteria](concepts.md#acceptance-criteria) from the spec.
