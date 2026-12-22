# Concepts

The spec describes what the feature must do. The plan divides the work into tasks. Each task gives an agent enough information to make and check one change without reading the whole spec or plan.

## One spec and one plan per scope

An **idea** describes a problem and why it matters. It can start as a conversation, a Markdown note, or both.

A **spec** defines the requirements for a feature. Each requirement has an ID and describes behavior or a constraint that you can check.

A **plan** is a collection of tasks. Each `[[tasks]]` table in the TOML plan describes one task. The spec and plan share a scope name, such as `mvp`.

## Task

| Field | Purpose |
| --- | --- |
| `id` | Identify the task within the plan. |
| `goal` | State the outcome of the task. |
| `acceptance` | State what demonstrates that the task is complete. |
| `scope` | Define what the agent may and may not change. |
| `requirements` | Link the task to the spec for review and traceability. |
| `depends_on` | Identify the tasks that must finish first. |
| `prompts` | Select reusable instructions by content hash. |
| `files` | Select the files and the parts of each file the agent needs. |

### Requirements and acceptance criteria

A requirement describes the feature. Task acceptance criteria describe the evidence for one change. For example, a requirement can specify callback order. A regression test must detect a change in that order.

The planning agent writes `acceptance` directly in each task. The plan reviewer compares the tasks with the spec in Git. If a requirement changes, use its ID to find the affected tasks and review their acceptance criteria.

The orchestrator does not parse the spec or derive acceptance criteria from requirement IDs. The building agent and the code reviewer use the criteria in the task.

### Example: `spec-mvp.md`

```markdown
# Result.validate_fanout

## FR-01: Callback execution

WHEN a caller supplies two callbacks to `Result.validate_fanout`,
THEN the function calls each callback exactly once, from left to right.

## NFR-01: VM compatibility

WHEN the caller uses either supported VM configuration,
THEN the callback count and order stay the same.
```

### Example: `plan-mvp.toml`

This example assumes the function already meets both requirements. The task adds regression coverage. The paths illustrate the test and the interface it uses.

```toml
[[tasks]]
id = "T1"
goal = "Add regression coverage for Result.validate_fanout."
requirements = ["FR-01", "NFR-01"]
depends_on = []
prompts = ["fd53ff1daed5"]

acceptance = [
  "The test fails if either callback runs zero times or more than once.",
  "The test fails if the second callback runs before the first.",
  "The test passes under both supported VM configurations."
]

scope = [
  "Change tests only.",
  "Reuse the existing test infrastructure.",
  "Do not change production code or dependencies."
]

files = [
  { path = "test/result_test.exs", mode = "full" },
  { path = "lib/result.ex", mode = "codemap" }
]
```

## Workflow

A **task** defines the outcome and the evidence that it is complete. A **workflow** defines the steps a project uses to reach that outcome. Task dependencies describe which work must finish first, not the steps within a task.

Agent Talk proposes three kinds of project workflow:

| Workflow | What the project decides |
| --- | --- |
| Plan | How to turn an idea into a spec and a plan, including how to review them. |
| Build | How to implement, check, and review a task. |
| Deploy | How to release a build and check the result in the target environment. |

For example, T1 must pass under both VM configurations. One project's Build workflow can run both configurations locally. Another can use CI and ask an independent agent to review the results. The task's acceptance criteria stay the same.

These are examples, not a fixed sequence. The workflow format and how a project selects a workflow remain open questions.

## Composable context

Context is the material an agent needs for a task. The task specifies what to include. It needs no separate context document.

### Prompts

Name each prompt `prompts/<domain>/<verb>-<object>-<hash>.md`. The directory identifies the area of work: `dev` for development or `docs` for documentation. The filename starts with the action so related tasks sort together.

Use the first 12 hexadecimal characters of the SHA-256 hash of the file contents as the prompt ID. Plans use the ID, not the path. Moving a file preserves its ID. After editing a prompt, update the filename suffix and the plans that should use the new version.

| Domain | Prompt | When to use it |
| --- | --- | --- |
| Development | [Implement code](../prompts/dev/implement-code-fd53ff1daed5.md) | Make the smallest complete change using the Ponytail guidelines. |
| Development | [Review simplicity](../prompts/dev/review-simplicity-109c3aeb92eb.md) | Check reuse, clarity, efficiency, and design. |
| Development | [Simplify code](../prompts/dev/simplify-code-e7e182143311.md) | Improve readability without changing behavior. |
| Documentation | [Review documentation](../prompts/docs/review-documentation-9ae9eb18a474.md) | Report findings on changes under `docs/` without editing files. |
| Documentation | [Write documentation](../prompts/docs/write-documentation-3006aee046e8.md) | Write technical prose in Simplified Technical English. |

During onboarding, record conventions for each area of the repository. Include only instructions the task needs. For example, omit a separate Astro prompt if the frontend prompt already covers those rules.

Use Review simplicity alone for findings only. To let the agent apply fixes, authorize edits in the Simplify task and select both prompts:

```toml
prompts = ["e7e182143311", "109c3aeb92eb"]
```

### File selection

Every task declares `files`. Use `files = []` if the task needs no existing files. Select the smallest useful part of each file.

| Mode | What the agent gets |
| --- | --- |
| `full` | The complete file when the task needs the implementation. |
| `codemap` | The signatures and types when the task needs only the interface. |
| `slice` | A line range. For example, `lines = [45, 80]` includes lines 45 through 80. Line numbers start at 1. |

## Context assembly

The planning agent selects the prompts and file references. The Elixir orchestrator resolves those references from the current revision. If a reference is missing or ambiguous, the orchestrator reports the task ID and the reference instead of starting the session.

The assignment contains the goal, acceptance criteria, scope, prompt text, and selected code. The orchestrator keeps the IDs, dependencies, and hashes out of the assignment. The agent needs neither the planning transcript nor unrelated tasks.
