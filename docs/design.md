# How Agent Talk organizes work

**Plan thoroughly. Build incrementally. Verify independently. Deploy explicitly.**

Three questions describe a task: **Where does it belong? What kind of work is it? What does it consume and produce?** The project structure answers the first question. A task category answers the second. Typed inputs and outputs answer the third.

## Project structure

A **project** represents one Git repository. The owner registers its checkout and settings. The **specification** describes what must be true. The **execution plan** is an ordered array of tasks for that specification. Each **task** asks for one independently checkable result. An **attempt** is one explicit run in a fresh session. A **review** checks the result against explicit criteria and records findings, evidence and a decision.

![A project has a specification with an execution plan. The plan lists Task 1, Task 2 and Task 3. Task 3 shows one attempt and its review. A specification review checks the integrated revision.](design.svg)

[Full-size diagram](design.svg) · [Suggested types and worked example](contracts.md#suggested-types) · [JSON Schema](../priv/schemas/workflow-v1.schema.json)

A project can have several specifications. A specification can have successive execution plans. The hub activates at most one plan per project. A task can have many attempts; each finished attempt gets at most one recorded hub decision. Never replace a failed attempt with a retry.

**How do we write the first plan?** Work directly from the project. The design calls this a standalone Plan task, not a hub command. Its inputs might be the owner's request and the existing repository. Its output is a specification. Another Plan task takes the reviewed specification and repository findings and produces the execution plan. Neither needs a fictitious parent plan. Creating a plan does not activate it.

## Task categories

**Plan → Build → Deploy** is the natural order of delivery, not a required sequence. Classify by purpose, not by file extension, prompt name or place in a list.

| Category | Purpose | Examples |
|---|---|---|
| **Plan** | Decide what to do, why and how. | Manage scope and dependencies, specify behavior, design a schema or infrastructure, forecast costs (FinOps), divide the work. |
| **Build** | Produce, improve or inspect an artifact without changing a running system. | Write Markdown, code or a schema; prepare a PR, diff, patch, change set or review report. |
| **Deploy** | Change a running system at a named target. | Apply a migration, provision infrastructure, change live configuration or roll out a build, including in development. |

For example, **choose** a database constraint (Plan), **write** its migration and tests (Build), **apply** it to a running database (Deploy). Writing a deployment script is Build. A readiness report is also Build, even if its prompt lives under `deploy/`. A read-only cost forecast is Plan. An applied change remains Deploy even when the only file it produces is a log.

The **contract** names inputs and outputs independently of category. An architecture decision and a release report can both be Markdown. A deployment record describes a change; it is not the change or permission to make it. A category never grants authority.

## How delivery works

[Open the full workflow diagram](delivery.svg) · [Read the typed handoffs](contracts.md) · [Follow the sign-in example](../WORKFLOW.md)

![Delivery processes and their inputs and outputs, from an owner request and Git repository to reviewed changes and an optional authorized deployment.](delivery.svg)

## One review, two scopes

| Scope | Subject and criteria | Outcomes and next action |
|---|---|---|
| **Task review** | The exact artifact from one attempt. Check task acceptance and domain risks. For code, this is code review. | **UPDATE** names a correction. The operator can request a new attempt. **PASS** means this result is ready for integration. |
| **Specification review** | The integrated revision or PR, checked against every scenario in the pinned specification. | **FAIL** identifies unmet requirements. Return to Plan or Build. **PASS** means the candidate meets the specification, not that it may be deployed. |

Record the subject, criteria, outcome, findings and independent evidence. Missing evidence leaves the review open. A passing test run or the author's own report cannot replace independent review. A report can accurately describe a failed candidate.

For **each Build task**, implement and test, simplify, rerun checks, then review the final artifact. Check the relevant domain: frontend behavior, backend correctness, infrastructure safety or factual accuracy. If the artifact changes, review the new version. Do not retry automatically.

For **deployment**, the owner must separately authorize the exact passing release and target. An authorized operator applies it and checks the live behavior. On uncertainty, stop and follow the approved recovery procedure. Delivery may end without deployment.

See the [current storage rules](contracts.md#current-storage) for how the existing hub records a task decision. It does not record specification reviews.

## Where the design comes from

These are practices we chose from specific versions, not evidence that they reduce cost or improve correctness here. The last column describes our choices, not requirements imposed by the source.

| Source inspected | Practice we use | How Agent Talk adapts it |
|---|---|---|
| [OpenSpec](https://github.com/Fission-AI/OpenSpec/blob/3a369962f6b0345c59a553a38c7d1fe4ffe85aa0/schemas/spec-driven/schema.yaml#L100-L110) | Write one requirement with observable WHEN/THEN scenarios. | Keep behavior in the spec. No mandatory proposal or archive workflow. |
| [GitHub Spec Kit](https://github.com/github/spec-kit/blob/ef49c03881f773da55019f50bc41156a6334ec43/templates/tasks-template.md#L14-L22) and [Agent Skills planning](https://github.com/addyosmani/agent-skills/blob/57d90c8b288b6d87787e6451f24af6e095ef4488/skills/planning-and-task-breakdown/SKILL.md#L25-L55) | Group independently testable work and identify paths and prerequisites. | Link tasks to requirement IDs. Order dependencies explicitly without scheduling them. |
| [Paseo handoff](https://github.com/getpaseo/paseo/blob/9ef2f5f61f59f5841f1f823cd02ac5eb0463f595/skills/paseo-handoff/SKILL.md#L25-L53) | Assume a fresh agent has no conversation history. | Supply only relevant decisions, constraints, paths and verified references, not the planning transcript. |
| [Superpowers planning](https://github.com/obra/superpowers/blob/522986dabe61efd8bee711a6ffe30df679cf6195/skills/writing-plans/SKILL.md#L96-L109) and [review](https://github.com/obra/superpowers/blob/522986dabe61efd8bee711a6ffe30df679cf6195/skills/subagent-driven-development/SKILL.md#L8-L10) | Specify interfaces and tests; review each task and the combined change. | Use one review model for individual results and the integrated revision. No automatic dispatch. |
| [Ponytail](https://github.com/DietrichGebert/ponytail/blob/c01848810e995f356b91dfcf5d1d24fa8c5dda67/skills/ponytail/SKILL.md#L23-L35) and [Anthropic code simplifier](https://github.com/anthropics/claude-plugins-official/blob/ceb9b72b4c4c20ad39efce780edd0aabe80ebce3/plugins/code-simplifier/agents/code-simplifier.md#L7-L14) | Reuse existing behavior and simplify the changed code without changing what it does. | Check every Build result. Leave already clear code alone. Rerun tests after edits. |
| [Agent Skills review](https://github.com/addyosmani/agent-skills/blob/57d90c8b288b6d87787e6451f24af6e095ef4488/skills/code-review-and-quality/SKILL.md#L26-L62) and [shipping](https://github.com/addyosmani/agent-skills/blob/57d90c8b288b6d87787e6451f24af6e095ef4488/skills/shipping-and-launch/SKILL.md#L8-L23) | Review correctness and architecture; define success and recovery before rollout. | Adapt the checklists as Markdown prompts only. Keep findings, independent review and owner approval separate. |

The three categories, two review scopes and explicit server authority are **Agent Talk design choices**. See [prompt influences](prompts.md#design-references), [research and limitations](research/task-format.md#evidence-behind-the-choices) and the [full walkthrough](../WORKFLOW.md).

**Available today:** authors prepare specs and tasks in Git. The hub runs approved tasks, retains permitted results and records one decision per finished attempt. The [logical contracts](contracts.md#current-storage) also describe work that is still manual: structured project-level planning, category and type checks, combined specification review and release. This design adds no execution permissions.
