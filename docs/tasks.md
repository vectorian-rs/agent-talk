# Plan, Build, Deploy

Classify an activity by the object it changes or checks. A check belongs to the same category as its subject.

| Category | Input → output | Activities |
|---|---|---|
| [Plan](../prompts/plan/) | Need → specification → verified plan | `create-spec`, `create-plan`, `verify-plan` |
| [Build](../prompts/build/) | Plan and source revision → candidate artifact and evidence | `implement`, `implement-backend`, `implement-frontend`, `implement-infra`, `create-formal-verification`, `simplify-implementation`, `verify`, `code-review`, `security-review` |
| [Deploy](../prompts/deploy/) | Candidate and target → running service and evidence | `review-release-changes`, `release`, `check-logs`, `review-finops`, `troubleshoot-incident` |

A running service can also be the input. For example, start an incident investigation in Deploy.
Return a diagnosis. Plan a repair separately if the service needs a code change. Skip unrelated activities.
Use one release prompt for development and production. Put the environment in the target.

## Preview one task now

Run this command in the Agent Talk checkout after `mix deps.get`:

~~~sh
mix plan.preview examples/project.json examples/plan.json B1
~~~

[Project settings](../examples/project.json) map targets to ordered stacks and list available tool guidance.
Set these once per project. Keep actual settings and [plans](../examples/plan.json) in the owning project.
The project supplies the architecture, commands, permissions and deployment policy. The planner selects existing targets.

The preview validates the whole plan and prints only B1 with its [prompt](prompts.md), files and digests.
B1 selects `build/implement-frontend`, Astro, TypeScript and mise. B2 reviews the diff. D1 checks development logs without stack guidance.
The preview starts no hub, attempt or harness. Keep its output private. The digest covers the rendered prompt. It excludes the task and target name.
The preview checks structure. It cannot verify artifact availability, task independence or approval.

## Write a plan

Give `plan/create-plan` the specification, project settings, available activity names and [example format](../examples/plan.json).
Return an ordered JSON array. Use one task per observable result. Use these fields:

| Field | Rule |
|---|---|
| `id` | Unique task label. Use 1–40 ASCII letters, digits, hyphens or underscores for IDs and targets. |
| `activity` | One Markdown selector, such as `build/code-review`. Its folder sets the category. |
| `target` | One project target. Set its stack list to `[]` when no stack guidance applies. |
| `input` | Name the revision or earlier output, scope and constraints. Include the facts needed for a fresh session. |
| `result` | State one observable outcome. |
| `check` | Give an independent check, expected result and evidence. |
| `methods`, `tools` | Optional lists of relevant verification and tool guidance. Guidance grants no permissions. |

Use `plan/verify-plan` to check coverage and read each task in isolation. Split tasks that need separate results or approvals.
Resolve an earlier output such as B1 to an exact revision and evidence before starting B2. Never rely on conversation history.

## RunTask contract

The [server MVP](mvp-spec.md) will own execution. Only preview works today. Keep two human checks:

1. Before Build, the owner approves the specification, plan, project settings and prompt versions at exact revisions.
2. Before merge, the owner approves the exact candidate revision after reviewing the evidence. Record release authority by artifact and target.

Recheck changed inputs. Retain all project controls. Merge approval alone grants no deployment authority.

For each operator request, select one task by ID from the reviewed plan. Reuse the preview resolver on the server.
Check the approved revisions, required evidence, target and execution profile. Stop on missing authority, inputs or changed pins.
Start one fresh session with the selected prompt, task and resolved input references. Return the attempt ID.
Record the output reference and check result. Stop on failure or uncertainty. Never dispatch the next task or retry automatically.

## Research and checks

| Source | Finding | Check here |
|---|---|---|
| [Evaluating AGENTS.md](https://arxiv.org/abs/2602.11988) | Extra repository context increased average cost without consistent success gains. | Exclude unrelated instructions and adjacent tasks. |
| [Impact of AGENTS.md](https://arxiv.org/abs/2601.20404) | Another sample showed lower median time and output tokens. | Keep necessary project rules. Measure time, tokens and independent acceptance together. |
| [SkillsBench](https://arxiv.org/abs/2602.12670) | Focused guidance outperformed exhaustive bundles in that benchmark. | Select one activity. Load only the target stacks and requested guidance. |
| [GEPA](https://arxiv.org/abs/2507.19457) | Feedback from evaluated attempts informed prompt revisions. | Keep the exact prompt version and [independent evidence](gepa.md). |

[Tests](../test/plan_test.exs) enforce task isolation, guidance selection and a local limit of 100 words per activity.
The studies establish no universal prompt limit or speed gain for Agent Talk.
