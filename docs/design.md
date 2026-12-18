# Project → Specification → Execution plan → Task → Attempt → Assessment

**Spend the effort on the specification and the execution plan. Keep execution small.** A person who never saw the planning conversation should be able to run one task and tell whether it worked.

![A project owns a specification. An execution plan divides it into tasks. One task has two attempts, each with a separate assessment.](design.svg)

[Full-size diagram](design.svg) · [Schemas and examples](contracts.md) · [JSON Schema](../priv/schemas/workflow-v1.schema.json)

## Specify what must be true

A **project** identifies the software and its owner-controlled settings. A **specification** (spec) describes a capability in that project. Ask about ambiguous behavior, boundaries and failure cases before choosing an implementation.

For email sign-in, “use the link once” is ambiguous. Does a security scanner use it up? Agree on each **requirement** and the **scenarios** that demonstrate it:

> Opening a link must not consume it. **When** a scanner opens a valid link, **then** no session starts and the user can still confirm.

Borrow this small part of [OpenSpec](https://openspec.dev/). Keep the behavior in Git. No separate proposal, change log or archive workflow is required.

## Decide how to deliver it

An **execution plan** is an ordered list of **tasks** for one spec at a reviewed revision. Investigate the repository here. Resolve design choices, select relevant context, map each requirement to checks and identify dependencies. Review this work before spending an attempt on it.

For example, reuse the existing session store. Give one task the link-opening handler and a check for scanner visits. Give another the confirmation handler and a check for repeated confirmation. Do not assign a generic exploration task to every plan.

## Execute one task and assess its result

A task describes one independently checkable result. An **attempt** records one explicit execution in a fresh session. Give it only the selected task, pinned instructions, necessary context and verified input references. If a material decision is missing, stop and fix the spec or execution plan. Never start the next task automatically.

An **assessment** records one independent decision on that attempt. If the scanner consumes the link, the result fails even if the command exited zero. If evidence is insufficient, leave it unassessed. A new attempt gets its own history. Verification never authorizes release.

A project may have many specs. A spec may have successive execution plans. The hub has at most one active plan per project. Each task can have zero or more attempts; each finished attempt can have **at most one** assessment. Artifacts belong to an attempt, not to the latest version of a task.

Prompts and skills are reusable instructions. The catalog names `plan/`, `build/` and `deploy/` select instructions, not mandatory stages. A release review can itself be a task; deployment still requires separate authority.

## Where the design comes from

| Project | Principle we adopt |
|---|---|
| [Ponytail](https://github.com/DietrichGebert/ponytail/blob/c01848810e995f356b91dfcf5d1d24fa8c5dda67/skills/ponytail/SKILL.md) | Make the smallest complete change, including the checks it needs. |
| [Paseo](https://github.com/getpaseo/paseo/blob/9ef2f5f61f59f5841f1f823cd02ac5eb0463f595/skills/paseo-handoff/SKILL.md) | Assume the receiving agent has no conversational context. |
| [OpenSpec](https://github.com/Fission-AI/OpenSpec/blob/3a369962f6b0345c59a553a38c7d1fe4ffe85aa0/schemas/spec-driven/schema.yaml) | Describe durable behavior through requirements and scenarios. |
| [Spec Kit](https://github.com/github/spec-kit/blob/ef49c03881f773da55019f50bc41156a6334ec43/templates/tasks-template.md) | Trace requirements through implementation and testing. |
| [Superpowers](https://github.com/obra/superpowers/blob/522986dabe61efd8bee711a6ffe30df679cf6195/skills/writing-plans/SKILL.md) | Identify concrete starting points, interfaces and verification steps. |
| [Agent Talk](contracts.md) | Pin immutable inputs, require explicit authority, reproduce the input to each execution and assess the result independently. |

See the [email sign-in workflow](../WORKFLOW.md) for the full example and the [hub reference](hub.md) for what the server enforces.
