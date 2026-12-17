# Task reference

Start with the [sign-in workflow](../WORKFLOW.md). Use this page to choose an activity and check a task file.

## Plan, Build, Deploy

Choose one activity by what it changes or checks. A plan review belongs to Plan. A code review belongs to Build.

| Category | Input → output | Activities |
|---|---|---|
| [Plan](../prompts/plan/) | Need → specification → reviewed plan | `create-spec`, `create-plan`, `verify-plan` |
| [Build](../prompts/build/) | Plan and source revision → candidate artifact and evidence | `implement`, `implement-backend`, `implement-frontend`, `implement-infra`, `create-formal-verification`, `simplify-implementation`, `verify`, `code-review`, `security-review` |
| [Deploy](../prompts/deploy/) | Candidate and target → running service and evidence | `review-release-changes`, `release`, `check-logs`, `review-finops`, `troubleshoot-incident` |

A running service can also be the input. For example, start an incident investigation in Deploy.
Return a diagnosis. Plan a repair separately if the service needs a code change. Skip unrelated activities.
Use one release prompt for development and production. Put the environment in the target.

## Preview one task now

Use [v1 tasks](contracts.md#2-task) for new plans. Save one JSON object per task. Supply the project settings, selected task ID and task files in the order you reviewed.

~~~sh
d=examples/checkout
mix task.preview "$d/project.json" ROOT-3 "$d/ROOT-1.json" "$d/ROOT-2.json" "$d/ROOT-3.json"
~~~

This validates all three files and prints only ROOT-3's instructions. Add `--json` immediately after `task.preview` for the combined `input`, prompt manifest, dependencies and requested configuration. The digest covers the public prompt, not the task. Keep the output private.

Each input file is limited to 64 KiB. Preview checks context path syntax, not the source tree, server policy or evidence. It opens no hub and starts no session.

## Write a plan

1. Give the planner the specification, [schema](../priv/schemas/task-v1.schema.json), [project settings](../examples/auth/project.json) and available prompts.
2. Define one observable result per task. State what must happen in `acceptance`. Describe how to test it in `check`.
3. List required earlier task IDs in `depends_on`. Use `[]` for none. A dependency identifies an input. It does not schedule work.
4. Review the tasks in isolation. Check that they cover each success and refusal case. Split tasks that need separate results or approvals.

Use explicit selectors such as `build/implement-backend` in `prompts`. Add stack guidance only when needed. The `tools` field requests capabilities. It does not grant them.

### Older array format

Only `mix plan.preview` uses the [legacy array](../examples/plan.json). It derives stack guidance from the [target](../examples/project.json). Its `tools` field selects prompt guidance, not capabilities.

~~~sh
mix plan.preview examples/project.json examples/plan.json B1
~~~

## RunTask contract

**Planned server behavior.** The [planned-task API](mvp-spec.md#planned-task-api) is not available today. Use local preview for task files.
The planned CLI infers the project from [`agent-talk.toml` at the Git worktree root](mvp-spec.md#project-discovery).
The file identifies the project only. The server will store one active plan per project and its progress in SQLite.
The proposed `agent-talk status` command reads progress through the API. `agent-talk preview B1` would inspect B1 from the active plan. Neither needs a state file.

Keep two human checks:

1. Before Build, the owner approves the specification, plan, project settings and prompt versions at exact revisions.
2. Before merge, the owner approves the exact candidate revision after reviewing the evidence. Record release authority by artifact and target.

Recheck changed inputs. Retain all project controls. Merge approval alone grants no deployment authority.

For each operator request, select one task by ID from the reviewed plan. Reuse the preview resolver on the server.
For each dependency, require a specific attempt, output revision or artifact digest and evidence reference from the same project and reviewed plan.
Never substitute the latest retry. Stop on missing authority, unresolved inputs, missing evidence or changed pins.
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
