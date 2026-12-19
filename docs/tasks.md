# Task reference

**One JSON file per task.** TOML identifies the project. Markdown describes behavior. The owner selects the order in private server configuration. Start with the [two minimal task files](#read-a-task-file) or the [full sign-in walkthrough](../WORKFLOW.md).

## Where files live

| Location | Purpose | Example |
|---|---|---|
| Git · `agent-talk.toml` | One key at the repository root. No tasks, paths or permissions. | `project_id = "web"` |
| Git · `.agent-talk/specs/sign-in.md` | Observable requirements and scenarios | [Markdown example](contracts.md#project-and-specification) |
| Git · `.agent-talk/tasks/<id>.json` | One [v1 object](../priv/schemas/task-v1.schema.json) per task. Filename matches ID. | `AUTH-1.json` |
| Agent Talk prompt catalog · Markdown | Reusable, immutable instructions selected by name | `build/implement-backend` |
| Private server configuration · JSON | [Plan selection](hub.md#activate-a-reviewed-plan): commit, spec ID, ordered task IDs. Also holds policy. | `"tasks": ["AUTH-1", "AUTH-2", "AUTH-3", "AUTH-4"]` |
| Hub · SQLite | Active revision, attempts and decisions. Read via authenticated API. | `agent-talk status` |

**No plan file to maintain.** The hub uses the owner's ordered selection, not a directory scan. The [example project.json](../examples/auth/project.json) supplies target and prompt settings to local preview only. It is not the project identifier, an execution plan or a hub credential. The [legacy array](#older-array-format) is not the format for new tasks.

## Write an execution plan

Start with the [specification and its scenarios](contracts.md#project-and-specification). Investigate the source, dependencies and interfaces before asking an agent to implement anything. Decide how to satisfy each requirement. Pass only the context each task needs. If a material decision is missing, return to the spec or execution plan.

An [execution plan](contracts.md#execution-plan-and-tasks) is an ordered list of tasks. Give the planner the specification, [task schema](../priv/schemas/task-v1.schema.json), [project settings](../examples/auth/project.json) and available [prompts](prompts.md). Save one JSON object per task. Keep focused tests with the change. Split the work when the result, evidence or required permission changes.

The logical task maps requirements and named inputs to one checkable result. Record prior decisions as constraints. In today's v1 files use `task_description.acceptance` for the behavior and `objective` for the deliverable. Use `context` for files to inspect and `constraints` for decisions the agent must preserve. Do not add new top-level keys.

## Choose instructions

The directories [`plan/`](../prompts/plan/), [`build/`](../prompts/build/) and [`deploy/`](../prompts/deploy/) organize instructions. They do not determine the category. DEV-1 uses release instructions but is **Build**: it produces a readiness report. Actually applying the release is **Deploy**.

For each Build task, test, simplify and retest. Ask an independent reviewer to check the exact result for its [domain](../WORKFLOW.md#4-implement-and-check-one-task-at-a-time). Request an update or pass that result. Review the integrated revision separately against the specification.

## Read a task file

These two complete examples use only required fields. They come from the [same plan](../WORKFLOW.md#2-split-the-work-into-tasks). They are not a two-task plan: AUTH-4 also needs AUTH-3, which needs AUTH-2. Use [all four files in order](#preview-one-task-now) to preview AUTH-4.

**[AUTH-1.json](../examples/auth/AUTH-1.json)** · No prerequisite.

~~~json
{
  "version": 1, "id": "AUTH-1", "target": "app", "depends_on": [],
  "harness": "pi", "model": "coding", "tools": ["read", "edit", "write", "bash"],
  "prompts": ["build/implement-backend"],
  "task_description": {
    "objective": "Protect /account with the app’s existing session check.",
    "acceptance": [
      "Without a valid session, the response exposes no account data.",
      "A valid session shows only the signed-in user’s account."
    ],
    "check": "Request the page with no cookie, an invalid cookie and a valid test session. Report the status and whether access matched the session. Omit personal data."
  }
}
~~~

**[AUTH-4.json](../examples/auth/AUTH-4.json)** · Depends on two earlier results.

~~~json
{
  "version": 1, "id": "AUTH-4", "target": "app", "depends_on": ["AUTH-1", "AUTH-3"],
  "harness": "pi", "model": "coding", "tools": ["read", "edit", "write", "bash"],
  "prompts": ["build/implement-backend"],
  "task_description": {
    "objective": "Use the auth package to confirm sign-in once and open /account.",
    "acceptance": [
      "Explicit confirmation creates one session and opens the correct account.",
      "A second confirmation with the same link creates no session."
    ],
    "check": "Open one link in two browsers. Confirm in each. Check the protected page in both browsers and report the session count."
  }
}
~~~

The [v1 schema](../priv/schemas/task-v1.schema.json) requires all nine top-level fields. Do not add fields or repeat keys. Labels use 1–40 ASCII letters, digits, underscores or hyphens. List entries must be unique.

| Field | How to choose the value |
|---|---|
| `version` | Use the number `1` for this format. It is not a revision counter. |
| `id` | Give the task a unique label in the plan. Save it as `.agent-talk/tasks/AUTH-4.json`. |
| `target` | Choose a key from the project’s `targets`. This task changes `app`. The release review concerns `dev`. |
| `depends_on` | List earlier task IDs whose results you need. AUTH-4 needs the protected page and the link flow. Use `[]` for none. |
| `harness` | Name the program that hosts the agent, here `pi`. Use a label, not a command. |
| `model` | Request a model by alias. Here `coding` is for implementation and `review` is for independent checks. |
| `tools` | Request only the capabilities the task needs. Use `[]` for none. A request grants no permissions. |
| `prompts` | Start with one activity, not a profile such as `@build`. Then list any [optional parts](prompts.md#composition). Nothing is added by default. |
| `task_description` | Describe one result and how to check it. The preview puts this section last. |

The two `tools` lists have different purposes. In [project.json](../examples/auth/project.json), `"tools": []` excludes all `tooling/` prompts. It does not restrict the agent’s capabilities. Each target also lists the allowed `stacks/` prompts. For example, `"app": []` means you cannot select `stacks/rust` for `app`.

### Describe the result

Use one nonblank line per entry. Omit optional lists when you do not need them.

| Field | Type | Question to answer |
|---|---|---|
| `objective` | Text | What single result do you want? |
| `acceptance` | Nonempty list of text | What must happen? Include refusal cases such as a second confirmation. |
| `check` | Text | How can a reviewer prove it? Name the test and the evidence. Agent Talk does not execute this text. |
| `context` (optional) | Nonempty list of paths | Which files should the agent inspect first? Use repository-relative paths, not file contents. |
| `constraints` (optional) | Nonempty list of text | What must stay unchanged? When must the agent stop? |

A successful first sign-in proves only the first acceptance condition. To check the second, try the same link in another browser. Confirm that only the first browser has a session.

## Preview one task now

~~~text
mix task.preview [--json] PROJECT.json ID TASK.json ...
~~~

Supply the project settings, selected ID and task files in reviewed order. This example includes AUTH-2 because AUTH-3 depends on it. Dependencies do not schedule work or supply earlier results.

~~~sh
d=examples/auth
mix task.preview "$d/project.json" AUTH-4 \
  "$d/AUTH-1.json" "$d/AUTH-2.json" "$d/AUTH-3.json" "$d/AUTH-4.json"
~~~

- **Text:** read the reusable prompt followed by AUTH-4. No other task description appears.
- **`--json`:** inspect `input` (the same text), `parts`, `depends_on` and the requested settings. The `digest` covers the reusable prompt only. Keep the output private.
- **Failure:** omit AUTH-3 and the preview rejects AUTH-4. A missing, repeated, self or forward dependency is invalid. The task number in an error counts files from 1.

The local renderer puts the prompt first, then `# Task ID (target)`, objective, Context, Constraints, Acceptance and Check. Omit absent sections. Preserve list order, ignore JSON object key order and use UTF-8, LF, blank lines between sections and one final newline. Compare the [rendered example](../examples/checkout/ROOT-1.preview.md). Reproducing the input does not guarantee the same answer.

Preview checks every supplied task against the schema, project and catalog. Each input file must fit in 64 KiB. Preview checks path syntax, not file existence. It does not start a session, resolve model access or check evidence.

### Older array format

`mix plan.preview PROJECT.json PLAN.json ID` checks the [legacy array](../examples/plan.json) and prints one task as JSON. It derives stack guidance from the [target](../examples/project.json). Its `tools` field selects prompt guidance, not capabilities.

~~~sh
mix plan.preview examples/project.json examples/plan.json B1
~~~

## RunTask contract

[Activate a plan and read status](hub.md#activate-a-reviewed-plan) from the worktree. The CLI infers the project from [`agent-talk.toml`](mvp-spec.md#project-discovery). The server stores one active plan per project and its progress in SQLite. [Run one planned task](hub.md#run-one-planned-task) after owner approval.

Keep two human checks:

1. Before execution, the owner approves the specification, plan, project settings and prompt versions at exact revisions.
2. Before merge, the owner approves the exact candidate revision after reviewing the evidence. Obtain separate release approval for the exact artifact and target.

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
