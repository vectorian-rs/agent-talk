# How Agent Talk organizes work

**Plan thoroughly. Build incrementally. Verify independently. Deploy explicitly.**

Keep three questions separate: **Where does a task belong?** (structure) **What is it for?** (category) **What goes in and comes out?** ([contracts](contracts.md))

## One operator, one laptop

Design for one person managing 3–10 projects on a trusted laptop, with 2–5 active at a time. Active means the operator is working on them, not that tasks run concurrently. Make switching projects easy. Do not enforce these numbers as limits.

Use the tools the operator has already signed into. Agent Talk should not issue credentials, ask the operator to sign in again or manage users, roles or project permissions. Register a project once so the server knows which checkout and commands to use. The operator can then browse, plan, run and review work without switching identities.

Keep the hub on loopback. Do not expose it on a shared network. Validate requests and keep execution, verification, approval and deployment separate. These checks protect the work; they do not require multiple people or accounts.

## How the workflow improves

Agent Talk coordinates existing coding tools. Its job is to make each attempt measurable and each result independently checkable. The workflow improves when evidence changes how the next task is done.

1. **Run** one task with a clear acceptance check and a known prompt version.
2. **Measure** the attempt. Link the inputs and tool configuration to the result, duration and [reported usage and cost](instrumentation.md) when available.
3. **Verify** the result against the acceptance check. A fast command that exits successfully can still produce the wrong behavior.
4. **Improve** one thing at a time. The operator chooses what to try and whether to keep it. Publish a new prompt version rather than overwriting the old one.

For example, if a patch passes unit tests but fails through the browser, add a browser scenario to the next task. Check whether the next patch passes that scenario. A single pass verifies the patch, not the general value of the new prompt.

The MVP records evidence for operator-led improvement. Controlled comparisons and automated prompt optimization are later work, not part of the [first delivery](implementation-plan.md#product-roadmap).

## Project structure

A project is a Git repository. Each specification describes observable behavior. Its execution plan orders tasks, each with one checkable result. An attempt runs one task in a fresh session. A review checks the result independently.

![A project has a specification with an execution plan. The plan lists Task 1, Task 2 and Task 3. Task 3 shows one attempt and its review. A specification review checks the integrated revision.](design.svg)

A project can have several specifications and successive plans, but the hub activates at most one plan per project. Each explicit retry creates a new attempt and preserves earlier decisions.

**Before the first plan**, work directly from the project. One Plan task turns the request into a specification. Another uses the reviewed specification and repository findings to produce the execution plan. Neither needs an active plan. Drafting a plan does not activate it.

## Task categories

**Plan → Build → Deploy** is the natural order of delivery, not a required sequence. Classify by purpose, not by file extension, prompt name or place in a list.

| Category | Purpose | Examples |
|---|---|---|
| **Plan** | Decide what to do, why and how. | Manage scope and dependencies, specify behavior, design a schema or infrastructure, forecast costs (FinOps), divide the work. |
| **Build** | Produce, improve or inspect an artifact without changing a running system. | Write Markdown, code or a schema; prepare a PR, diff, patch, change set or review report. |
| **Deploy** | Change a running system at a named target. | Apply a migration, provision infrastructure, change live configuration or roll out a build, including in development. |

**Choose** a database constraint (Plan), **write** its migration (Build), **apply** it (Deploy). A readiness report is Build even with a `deploy/` prompt. Neither the file format nor the category grants permission.

## How delivery works

[Full-size diagram](delivery.svg) · [Sign-in walkthrough](../WORKFLOW.md)

![Delivery processes and their inputs and outputs, from an owner request and Git repository to reviewed changes and an optional authorized deployment.](delivery.svg)

## One review, two scopes

| Scope | Subject and criteria | Outcomes and next action |
|---|---|---|
| **Task review** | The exact artifact from one attempt. Check task acceptance and domain risks. For code, this is code review. | **UPDATE** names a correction. The operator can request a new attempt. **PASS** means this result is ready for integration. |
| **Specification review** | The integrated revision or PR, checked against every scenario in the pinned specification. | **FAIL** identifies unmet requirements. Return to Plan or Build. **PASS** means the candidate meets the specification, not that it may be deployed. |

For every Build result, test, simplify and retest. Ask an independent reviewer to check the exact result for its [domain](../WORKFLOW.md#4-implement-and-check-one-task-at-a-time). Changed results need fresh review. Missing evidence leaves the decision open.

The [hub](contracts.md#attempt) records one decision per finished attempt at most. Operators handle Git integration, specification review and release. Deployment requires separate owner approval for the exact release and target.

## Repeat the design review

Give the [review prompt](../prompts/verification/4a4496fa8315-design-review.md) and two Git revisions to a fresh reviewer. For example: “Apply this Markdown to `origin/main` and `HEAD`.” It is not in the active `compose` catalog. The prompt contains the 25 checks and suggested thresholds. Score the design, not release readiness.

| Original review | Simplicity | Clarity | Usability | Minimalism | Correctness | Mean |
|---|---:|---:|---:|---:|---:|---:|
| Main `2ee5d99` | 7 | 6 | 6 | 8 | 8 | **7.0** |
| PR #52 `5b447ce` | 8 | 9 | 7 | 7 | 9 | **8.0** |

These are judgments before simplification, not measurements. The hierarchy and two review scopes clarified ownership and acceptance. A parallel task schema and two sign-in plans added work without helping users. Keep one task format, one example and [four contracts](contracts.md). Drafting plans in the browser and integrating reviewed changes remain [product gaps](implementation-plan.md#product-roadmap).

## Where the design comes from

These sources informed our choices. They do not prove better results in Agent Talk.

| Source inspected | Practice we use | How Agent Talk adapts it |
|---|---|---|
| [OpenSpec](https://github.com/Fission-AI/OpenSpec/blob/3a369962f6b0345c59a553a38c7d1fe4ffe85aa0/schemas/spec-driven/schema.yaml#L100-L110) | Write one requirement with observable WHEN/THEN scenarios. | Keep behavior in the spec. No mandatory proposal or archive workflow. |
| [GitHub Spec Kit](https://github.com/github/spec-kit/blob/ef49c03881f773da55019f50bc41156a6334ec43/templates/tasks-template.md#L14-L22) and [Agent Skills planning](https://github.com/addyosmani/agent-skills/blob/57d90c8b288b6d87787e6451f24af6e095ef4488/skills/planning-and-task-breakdown/SKILL.md#L25-L55) | Group independently testable work and identify paths and prerequisites. | Link tasks to requirement IDs. Order dependencies explicitly without scheduling them. |
| [Paseo handoff](https://github.com/getpaseo/paseo/blob/9ef2f5f61f59f5841f1f823cd02ac5eb0463f595/skills/paseo-handoff/SKILL.md#L25-L53) | Assume a fresh agent has no conversation history. | Supply only relevant decisions, constraints, paths and verified references, not the planning transcript. |
| [Superpowers planning](https://github.com/obra/superpowers/blob/522986dabe61efd8bee711a6ffe30df679cf6195/skills/writing-plans/SKILL.md#L96-L109) and [review](https://github.com/obra/superpowers/blob/522986dabe61efd8bee711a6ffe30df679cf6195/skills/subagent-driven-development/SKILL.md#L8-L10) | Specify interfaces and tests; review each task and the combined change. | Use one review model for individual results and the integrated revision. No automatic dispatch. |
| [Ponytail](https://github.com/DietrichGebert/ponytail/blob/c01848810e995f356b91dfcf5d1d24fa8c5dda67/skills/ponytail/SKILL.md#L23-L35) and [Anthropic code simplifier](https://github.com/anthropics/claude-plugins-official/blob/ceb9b72b4c4c20ad39efce780edd0aabe80ebce3/plugins/code-simplifier/agents/code-simplifier.md#L7-L14) | Reuse existing behavior and simplify the changed code without changing what it does. | Check every Build result. Leave already clear code alone. Rerun tests after edits. |
| [Agent Skills review](https://github.com/addyosmani/agent-skills/blob/57d90c8b288b6d87787e6451f24af6e095ef4488/skills/code-review-and-quality/SKILL.md#L26-L62) and [shipping](https://github.com/addyosmani/agent-skills/blob/57d90c8b288b6d87787e6451f24af6e095ef4488/skills/shipping-and-launch/SKILL.md#L8-L23) | Review correctness and architecture; define success and recovery before rollout. | Adapt the checklists as Markdown prompts only. Keep findings, independent review and owner approval separate. |

See also [prompt influences](prompts.md#design-references) and [research limitations](research/task-format.md#evidence-behind-the-choices).
