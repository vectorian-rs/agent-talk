# Execution plans

A feature plan records decisions that differ between features. The executor expands it into a complete, reviewable task graph. The agent and the developer use the same plan format.

## From project to feature

```text
First setup       onboarding → project stack and local mise tasks
New work          specify → reviewed idea, spec, design and contracts
Existing spec     plan-features → draft plans → review → developer approval
Each feature      approved revision → tasks → attempts and evidence
```

Select a name for each idea, for example `mvp`. The executor binds `{name}` in project file selections and write paths to that name for this run only. `idea-mvp.md` leads to `spec-mvp.md` and `execution-plans/mvp/` under `agent-talk/`. Multiple specs can progress in parallel.

Start a planning workflow directly from the project definitions. Supply the assignment, files and approved write paths as for any workflow instance. For onboarding, include the stack and each intended mise file. The executor records this run before any feature plan exists.

Pass the approved spec, design and contracts to `plan-features` as files. Skip completed work: an existing spec does not need another idea review. A feature plan does not generate itself.

## Candidate format

For `output = "execution-plans"`, the executor supplies this contract with the input. Return `OK` and a summary, followed by one fenced `toml` block per feature. On `ERR`, report the affected feature and missing inputs. Never replace an approved revision with an unreviewed output.

Each block represents one feature. Use `[plan]` for the first four rows and `[workflows.<id>]` for each instance. See [project status](../agent-talk/execution-plans/mvp/01-project-status.toml) for one workflow and [user login](../examples/user-login/execution-plan.toml) for several.

| Field | Rule |
| --- | --- |
| `id`, `goal` | Stable ID within this spec and one observable result. |
| `requirements`, `acceptance` | Requirement IDs and checks for this PR. |
| `depends_on` (plan) | Plan IDs in this spec whose results must be available first. Default `[]`. |
| `blocked_by` | Unresolved inputs. A nonempty list prevents dispatch. |
| `uses` | Defaults to the table key. Set it when naming separate instances of one workflow. |
| `goal`, `files` | Optional assignment and file selections for this instance. Append instance files after the workflow's shared files. |
| `write_paths` | Map task names to approved write scopes. Missing entries retain task defaults. |
| `depends_on` (workflow) | Additional prerequisites for the first task, as `instance.task` IDs. |
| `on_failure` | Map a local task to a qualified correction target. Omit to keep the workflow route. No route means stop for inspection. |
| `directory`, `args` | Optional worktree-relative directory and literal arguments for the instance's command tasks. Append arguments after `--`. |

## Execution plan filenames

After validating the dependencies, the executor names each file `agent-talk/execution-plans/<name>/<level>-<id>.toml`. Start at `01` for plans without prerequisites. Otherwise add one to the highest prerequisite level. Recalculate levels when dependencies change.

Numbers help readers find a starting point. They are not execution barriers. `05-pi-attempts` needs `03-agent-input` and `04-attempt-history`, not `05-comparison-export`. Refer to plans by spec name and stable ID, never by number or file hash.

## Resolve before execution

1. Verify both [definition pins](concepts.md#where-definitions-live). Merge project overrides by key, replacing lists in full. Reject unknown references and dependency cycles. Keep the approved command policy fixed.
2. Expand each use into `instance.task` IDs. Convert the ordered steps to dependency edges. Add the explicit prerequisites. Reject cycles, unknown targets and overlapping concurrent writes. Never infer order from phases or table order.
3. Resolve prompt pins, files, scopes, command arrays and limits. Check paths stay in the worktree. Reject missing local tasks, unapproved commands, `mise exec` and attempts to add another command. Report missing inputs against the affected plan.
4. Present the expanded graph for review. Store the approved revision with its resolved definitions and prompt hashes. Do not fetch newer defaults during a run. At attempt start, capture the current file selections and feedback separately.

A failure route never adds a start dependency. A `recovery` task is available only through a failed check and developer approval. A rollback ends the failed branch; it cannot turn a failed deployment into a pass.

## One view for the CLI, API and UI

```text
project → spec → plan → run → phase → workflow → task → attempt
                              build   backend    verify   2
```

Use the same project, spec, plan, run and task IDs in each interface. Group tasks by phase and workflow for display. Show prerequisites, current state, blocking reason, permitted actions and the latest attempt. Open an attempt to see its input, result, findings and changes.

| Operation | CLI example | Local HTTP API | UI |
| --- | --- | --- | --- |
| Inspect a run | `run show R` | `GET /runs/R` | Phase and workflow tree |
| Inspect a task | `task show R backend.verify` | `GET /runs/R/tasks/backend.verify` | Task and attempt history |
| Request a start | `task start R backend.verify` | `POST /runs/R/tasks/backend.verify/start` | Start action |
| Request a retry | `task retry R backend.implement` | `POST /runs/R/tasks/backend.implement/retry` | Retry with findings |

These are proposed interfaces. The same application logic checks approvals, dependencies and limits for every request. The [spec](../agent-talk/spec-mvp.md#open-questions) keeps unresolved approval decisions explicit.
