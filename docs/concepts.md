# Concepts

The planning agent decides what each task needs. The Elixir orchestrator reads the selected material and starts a session for the task. The building agent gets a single atomic task.

## The list of concepts

Spec:

Plan:

## One spec and one plan per scope

An idea can start as a conversation, a Markdown note, or both. The MVP needs two files:

| File            | Purpose                                                                                  |
| --------------- | ---------------------------------------------------------------------------------------- |
| `spec-mvp.md`   | Describe what the feature must do. Give each requirement an ID and a WHEN/THEN scenario. |
| `plan-mvp.toml` | Describe how to build the feature. Store each task in a `[[tasks]]` table.               |

The plan is the collection of tasks. It needs no separate task files or Markdown copy. The spec and plan share the same scope name. For example, `plan-mvp.toml` refers to requirements in `spec-mvp.md`.

## Workflow

### Planning

| Step                                     | What the session needs                                       | Result                                     |
| ---------------------------------------- | ------------------------------------------------------------ | ------------------------------------------ |
| Discuss the idea                         | The idea and the user's answers                              | A draft spec                               |
| Simplify the spec                        | The draft spec and the agreed constraints                    | A simpler spec with the same requirements  |
| Apply Simplified Technical English (STE) | The simpler spec and the STE prompt                          | The final spec                             |
| Write the plan                           | The final spec, repository conventions, and relevant code    | A draft plan with precise tasks            |
| Review the plan                          | The spec, the draft plan, and the sources the tasks refer to | A final plan that covers every requirement |

These steps update the same two files. Draft and final describe the state of a file, not separate files. See [Planning](planning.md) for the relationship between requirements and tasks.

### Building

Start a separate session for each task. Run independent tasks in parallel. For example, a frontend task can use an agreed API contract without the backend implementation. If the task needs the backend result, declare the dependency in the plan.

### Deploying

Give the deployment session the build to release, the target environment, the release instructions, and the checks for that release.

## Composable context

Context is the material a session needs to do its work. It is not a separate document. For building, the task specifies what to include.

| Component             | When to include it                                                                                                      |
| --------------------- | ----------------------------------------------------------------------------------------------------------------------- |
| Base prompt           | When its rules apply to the work. Use STE to edit technical prose and Ponytail to write code.                           |
| Repository prompt     | When the task needs the project's conventions for an area such as the frontend, backend, or infrastructure.             |
| Role prompt           | Only when the instruction omits a responsibility. For example, a review prompt can define what the reviewer must check. |
| Stack prompt          | Only when the task needs technology-specific rules that the repository prompt does not cover.                           |
| Requirements and code | Only when the task needs them to implement or check the change.                                                         |

During onboarding, record how the repository handles each area. For example, the frontend prompt can describe the project's Astro components and checks. A task that says “Implement the frontend timeline” then needs neither a frontend role nor a separate Astro prompt.

### Prompt organization

Directories help people find prompts. The orchestrator resolves each prompt by the first 12 hexadecimal characters of its SHA-256 content hash. Moving a prompt does not change its ID. Editing its contents does.

```text
prompts/
├── base/
│   ├── fd53ff1daed5-ponytail.md
│   └── 3006aee046e8-simplified-technical-english.md
├── roles/
└── stacks/
```

The planning agent selects the prompts for each task. The orchestrator does not load a directory by default.

## Example: `plan-mvp.toml`

This example uses illustrative repository paths. Both tasks use the Ponytail prompt. T2 needs the event type that T1 defines.

```toml
[[tasks]]
 id = "T1"
 goal = "Add regression coverage for Result.validate_fanout."
 requirements = ["FR-01"]
 depends_on = []
 prompts = ["fd53ff1daed5"]

 acceptance = [
   "Both callbacks execute exactly once.",
   "The first callback executes before the second.",
   "The regression test passes under both VM configurations."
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

## Acceptance criteria

The spec defines the acceptance criteria once, as WHEN/THEN scenarios. Each task refers to them through `requirements`. Tasks have no `checks` field.

The orchestrator includes the scenarios for the selected requirements in the task context. The building agent uses them to check the change. If several tasks contribute to one requirement, check the complete scenario after those tasks finish.

## Context assembly

**The planning agent selects.** Put the instructions and task-specific constraints in the task. Select the prompt IDs, requirement IDs, and file paths. Choose the smallest useful part of each file:

| Mode      | What the orchestrator reads                                             |
| --------- | ----------------------------------------------------------------------- |
| `full`    | The complete file when the task needs the implementation.               |
| `codemap` | The signatures and types when the task needs only the interface.        |
| `slice`   | The specified lines, including both endpoints. Line numbers start at 1. |

**The orchestrator resolves.** After the dependencies finish, read the selected prompts, requirement sections, and file contents from the current revision. Stop before starting the session if a reference is missing or ambiguous. Report the task ID and the reference.

**The building agent implements and checks.** The session starts with the selected material. The agent does not need to find the files or read them again to understand the task. Omit the planning transcript, unrelated requirements, and other tasks.
