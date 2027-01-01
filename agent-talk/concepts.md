# Agent Talk concepts

The project defines what the work means. Agent Talk runs it and records what happened.

```text
Input → Execution → Output + Verdict
  ↑                     │
  └────── Feedback ─────┘
```

Three definitions in TOML. One runtime record in SQLite.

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
