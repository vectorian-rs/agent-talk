# Agent Talk concepts

A **project** groups the configuration, knowledge, reusable definitions, execution plans and history for one body of work. The project defines what the work means and how to check the result.

An **operator** is an agent in an interactive session with the developer. It can use the project API to inspect or request approved work. Research and discussion outside a workflow do not create attempts.

```text
Input → Execution → Output + Verdict
  ↑                     │
  └────── Feedback ─────┘
```

Agent Talk runs configured work through four primitives. Three are definitions in TOML. One is a runtime record in SQLite.

| Primitive | Responsibility |
| --- | --- |
| Task | Define a unit of work: inputs, executor and expected outputs. |
| Workflow | Compose tasks and define transitions based on verdicts. |
| Execution plan | Instantiate workflows with concrete inputs, dependencies and execution policies. |
| Attempt | Record one task execution, its inputs, outputs, verdict and instrumentation. |

A task runs an agent or an approved command. Its inputs can include prompts, selected files, outputs from earlier attempts and feedback.

An `OK` verdict can advance or complete the workflow. An `ERR` can stop it or route findings to a task for correction. The execution plan limits what can run without further approval.

A retry creates a new attempt linked to the failure. It never replaces the failed attempt. A successful attempt is not developer acceptance of its output.

Names and phases do not determine execution. Dependencies, verdicts and policy do.

**Evaluation** compares attempts against the same checks. For example, vary the guidance a task receives while keeping the tools it can use fixed. Compare verified results, retries and elapsed time. A faster response alone does not show improvement.
