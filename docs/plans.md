# Execution plans

An [execution plan](concepts.md#execution-plan) selects workflows and binds inputs, dependencies and policies. In this project we write one plan per feature and deliver it in one pull request. That is our convention, not a rule for every project.

## From project to feature

```text
Idea + stack + concepts → draft specification → review → developer acceptance
Approved specification + stack + workflow and task definitions → draft plans
Reviewed plan → developer approval → attempts and evidence
```

Select a name for each idea, for example `mvp`. The executor binds `{name}` in project file selections and write paths to that name for this run only. `idea-mvp.md` leads to `spec-mvp.md` and `execution-plans/mvp/` under `agent-talk/`. Each name has its own set of plans.

For a new specification, give both the writer and the reviewer the [idea](../agent-talk/idea-mvp.md), [stack](../agent-talk/stack.md) and [concepts](../agent-talk/concepts.md) as files. Review findings supplement these files; they do not replace them. Keep the existing specification and plans out of an independent generation trial.

For an existing approved specification, start with `plan-features`. Include relevant design decisions and contracts. Review the drafts before replacing any active plan.

**Current scope:** Agent workflows need an execution plan to start. Use separate plans for `specify` and `plan-features`. The plans returned by the agent are drafts, not instructions to run them.

### Review and accept a specification

1. Start `specify`. Approve each task separately. If `review-idea` returns `ERR`, resolve its questions before starting a new run.
2. Inspect the Markdown from `write-spec`. The writer does not edit the project. Approve `review-spec` to check the latest draft against the three sources.
3. On `ERR`, inspect the findings. For a draft error, approve a correction. The writer receives the rejected draft in the run evidence and the findings as feedback. Review the replacement. If a decision changes a source, start a new run instead.
4. On `OK`, show the developer the exact reviewed draft and both attempt IDs. Only the developer can accept it. Record the decision with the writer and reviewer IDs in the project change. Save only the accepted Markdown, without the verdict or summary, to `agent-talk/spec-mvp.md` for the MVP.

Keep feature design separate. Start `plan-features` with the accepted file. If plan review fails, the generator receives its last draft through `previous-output` and the review findings as feedback. Inspect and approve the correction, then review the replacement set.

## Candidate format

The `generate-plans` task defines its expected result in `output`. Return `OK` and a summary, followed by one fenced `toml` block per feature. On `ERR`, report the affected feature and missing inputs. Never replace an approved revision with an unreviewed output.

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

In this project, check dependencies and name each file `agent-talk/execution-plans/<name>/<level>-<id>.toml`. Start at `01` for plans without prerequisites. Otherwise add one to the highest prerequisite level. Recalculate levels when dependencies change.

Numbers help readers find a starting point. They are not execution barriers. `05-pi-attempts` needs `03-agent-input` and `04-attempt-history`, not `05-comparison-export`. Refer to plans by spec name and stable ID, never by number or file hash.

## Resolve before execution

1. Verify both [definition pins](concepts.md#where-definitions-live). Merge project overrides by key, replacing lists in full. Reject unknown references and dependency cycles. Keep the approved command policy fixed.
2. Expand each use into `instance.task` IDs. Convert the ordered steps to dependency edges. Add the explicit prerequisites. Reject cycles, unknown targets and overlapping concurrent writes. Never infer order from phases or table order.
3. Resolve prompt pins, files, scopes, command arrays and limits. Check paths stay in the worktree. Reject missing local tasks, unapproved commands, `mise exec` and attempts to add another command. Report missing inputs against the affected plan.
4. Present the expanded graph for review. Store the approved revision with its resolved definitions and prompt hashes. Do not fetch newer defaults during a run. At attempt start, capture the current file selections and feedback separately.

A failure route is not a prerequisite. It can return work to an earlier task. The current browser asks for approval before each attempt, including a retry. Our deployment workflow also declares a recovery-only task. Its intended effect is to roll back a failed deployment, not turn that failure into a pass.

## One view for the CLI, API and UI

### Inspect project progress

A workflow describes what can run. To find out what actually ran, inspect the recorded attempts. Browsing settings, expanding a workflow and previewing a task do not start work.

Open **Settings** at `/ui` to check the full configuration path, runtime version and project defaults. Expand a workflow under its phase to inspect the tasks and commands available in this project.

Use **Progress** to follow work across runs. Two views are available today:

| View | What to inspect |
| --- | --- |
| **Execution plans** | Open a plan for its goal, dependencies and task previews. Follow a recorded run to see workflow progress and the next eligible task or blocker. |
| **Attempt history** | Open an attempt for execution details, agent or command output, recorded changes and other evidence. Inspect the verification attempt for check results. |

For example, an implementation marked `OK` does not establish that verification passed. Open the implementation attempt and select **View workflow and next task**. Check the same run for a verification attempt and its verdict. If none is recorded, verification is unconfirmed. Running the check requires a separate approval.

### Proposed Progress views

**Overview** would bring together currently running tasks, runs awaiting approval, failed executions and recent activity. Each entry should link to the relevant run or attempt. A run belongs under **Awaiting approval** only when the server identifies an eligible next action. A blocked task is not awaiting approval.

**Comparisons** is a future view for comparing results, retries, time and cost across comparable runs. See [evaluation](evaluation.md) for how to select and interpret evidence.

### Follow an approved task

Long tasks can outlast an HTTP request. The browser redirects to the recorded attempt and refreshes it every two seconds while it runs. The [local API](../agent-talk/design/mvp/local-api.md#poll-an-approved-task) returns a UUID so clients can poll without resubmitting. A finished task can still have an `ERR` verdict.

The browser and JSON routes call the same application functions for prerequisites, blockers, permitted actions and attempt IDs. The CLI can build on these decisions without implementing workflow rules.
