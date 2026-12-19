# How Agent Talk organizes work

**Plan thoroughly. Build incrementally. Verify independently. Deploy explicitly.**

Three questions describe a task: **Where does it belong? What kind of work is it? What does it consume and produce?** The project structure answers the first question. A task category answers the second. Typed inputs and outputs answer the third.

## Project structure

A **project** represents one Git repository. The owner registers its checkout and settings. The **specification** describes what must be true. The **execution plan** is an ordered array of tasks for that specification. Each **task** asks for one independently checkable result. An **attempt** is one explicit run in a fresh session. An **assessment** records an independent decision on that attempt.

![A project has a specification with an execution plan. The plan lists Task 1, Task 2 and Task 3. Task 3 shows one attempt and its assessment.](design.svg)

[Full-size diagram](design.svg) · [Suggested types and worked example](contracts.md#suggested-types) · [JSON Schema](../priv/schemas/workflow-v1.schema.json)

A project can have several specifications. A specification can have successive execution plans. The hub activates at most one plan per project. A task can have many attempts; each finished attempt gets at most one assessment. Never replace a failed attempt with a retry.

**How do we write the first plan?** Start with a Plan task directly under the project. Its inputs might be the owner's request and the existing repository. Its output is a specification. Another Plan task takes the reviewed specification and repository findings and produces the execution plan. Neither needs a fictitious parent plan. Creating a plan does not activate it.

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

![Plan the work, repeat the Build checks per task, assess the integrated candidate against the specification, then obtain explicit authorization before Deploy.](workflow.svg)

1. **Plan.** Resolve ambiguity with the owner. Specify success, failure and boundaries. Inspect the repository, choose interfaces, estimate cost where relevant and settle technical decisions. Map every requirement to tasks and checks. Review the [detailed execution plan](contracts.md#execution-plan-and-tasks) before execution.
2. **Build one result.** Implement and test, simplify without changing behavior, rerun checks and review the exact result for its domain. Assess it independently. Do this for every Build task, whether backend, frontend, infrastructure or documentation. Stop on missing decisions or inputs. If another session changes the candidate, review the new result, not its predecessor.
3. **Assess the specification.** Test the integrated candidate against every scenario. Individual tasks can all pass while their interfaces disagree. A missing requirement goes back to Plan; a faulty implementation goes back to Build. Missing evidence leaves the decision open.
4. **Deploy only when requested.** For a verified candidate, obtain separate owner approval for the exact artifact and target. An authorized operator applies the change, checks the live revision and behavior, and assesses the deployment. If the result is uncertain, stop and follow the approved recovery procedure. Never retry automatically.

| Assessment | Question | Example of failure |
|---|---|---|
| Task | Does this attempt satisfy its task? | Opening a sign-in link consumes it. |
| Specification | Do the combined artifacts satisfy the reviewed specification? | The page and handler pass isolated tests, but the form posts to the wrong route. |

A verified report is not proof that the reported system works. A verified specification is not release approval. A documentation-only change can end without deployment.

## Where the design comes from

These are practices we chose from specific versions, not evidence that they reduce cost or improve correctness here. The last column describes our choices, not requirements imposed by the source.

| Source inspected | Practice we use | How Agent Talk adapts it |
|---|---|---|
| [OpenSpec](https://github.com/Fission-AI/OpenSpec/blob/3a369962f6b0345c59a553a38c7d1fe4ffe85aa0/schemas/spec-driven/schema.yaml#L100-L110) | Write one requirement with observable WHEN/THEN scenarios. | Keep behavior in the spec. No mandatory proposal or archive workflow. |
| [GitHub Spec Kit](https://github.com/github/spec-kit/blob/ef49c03881f773da55019f50bc41156a6334ec43/templates/tasks-template.md#L14-L22) and [Agent Skills planning](https://github.com/addyosmani/agent-skills/blob/57d90c8b288b6d87787e6451f24af6e095ef4488/skills/planning-and-task-breakdown/SKILL.md#L25-L55) | Group independently testable work and identify paths and prerequisites. | Link tasks to requirement IDs. Order dependencies explicitly without scheduling them. |
| [Paseo handoff](https://github.com/getpaseo/paseo/blob/9ef2f5f61f59f5841f1f823cd02ac5eb0463f595/skills/paseo-handoff/SKILL.md#L25-L53) | Assume a fresh agent has no conversation history. | Supply only relevant decisions, constraints, paths and verified references, not the planning transcript. |
| [Superpowers planning](https://github.com/obra/superpowers/blob/522986dabe61efd8bee711a6ffe30df679cf6195/skills/writing-plans/SKILL.md#L96-L109) and [review](https://github.com/obra/superpowers/blob/522986dabe61efd8bee711a6ffe30df679cf6195/skills/subagent-driven-development/SKILL.md#L8-L10) | Specify interfaces and tests; review each task and the combined change. | Require a domain review and a separate specification assessment. No automatic dispatch. |
| [Ponytail](https://github.com/DietrichGebert/ponytail/blob/c01848810e995f356b91dfcf5d1d24fa8c5dda67/skills/ponytail/SKILL.md#L23-L35) and [Anthropic code simplifier](https://github.com/anthropics/claude-plugins-official/blob/ceb9b72b4c4c20ad39efce780edd0aabe80ebce3/plugins/code-simplifier/agents/code-simplifier.md#L7-L14) | Reuse existing behavior and simplify the changed code without changing what it does. | Check every Build result. Leave already clear code alone. Rerun tests after edits. |
| [Agent Skills review](https://github.com/addyosmani/agent-skills/blob/57d90c8b288b6d87787e6451f24af6e095ef4488/skills/code-review-and-quality/SKILL.md#L26-L62) and [shipping](https://github.com/addyosmani/agent-skills/blob/57d90c8b288b6d87787e6451f24af6e095ef4488/skills/shipping-and-launch/SKILL.md#L8-L23) | Review correctness and architecture; define success and recovery before rollout. | Adapt the checklists as Markdown prompts only. Keep findings, independent assessment and owner approval separate. |

The three categories, two assessment scopes and explicit server authority are **Agent Talk design choices**. See [prompt influences](prompts.md#design-references), [research and limitations](research/task-format.md#evidence-behind-the-choices) and the [full walkthrough](../WORKFLOW.md).

**Available today:** authors prepare specs and tasks in Git. The hub runs approved tasks, retains permitted results and records one decision per finished attempt. The [logical contracts](contracts.md#current-storage) also describe work that is still manual: structured project-level planning, category and type checks, combined specification review and release. This design adds no execution permissions.
