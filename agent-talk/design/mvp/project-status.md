# Project status

A developer needs to see how a project is configured before the first run. The project structure and the state of a run come from different sources.

| Developer needs to see | Evidence | Feature |
| --- | --- | --- |
| Configured phases, workflows and tasks | Project settings, workflows and tasks in TOML | VIS-03, this PR |
| Failed tasks and blocked successors | Attempts and execution history | VIS-02, later PRs |

## Why this comes first

VIS-02 starts with a failed review. Planning from that scenario alone made the first view depend on execution history. The missing scenario was a developer opening a configured project before the first run. That became VIS-03.

To find a similar split, list the fields in the requested view and identify the source of each one. Keep the fields that are useful together before the first state change. Here both interfaces use the same three files, so they belong in one PR.

The test for this boundary is a project with no plans, database or past runs. Rename a phase, update its workflow references and repin the file. Both views must change without an application code change.

## Interface

- `mix agent_talk.status` prints the project tree from the current directory and exits.
- `mix agent_talk.status --web` serves one EEx page at `http://127.0.0.1:4000/status`. Reload the files on each request. Use native HTML details for task settings.

Both views use one loader. Show the directory name and path, active definition pins, harness, model, thinking level, timeout, attempt limit and concurrency limit. Group workflows by the declared phases. Preserve phase and task order. Count task definitions once but show every use.

Show a task's executor, prompt references or command, effective limits and failure target. Show recovery separately from normal steps. For example:

```text
build
  develop
    implement      agent
    verify         command   ERR → implement
    review-code    agent     ERR → implement
  integrate
    verify         command
```

Use project-relative definition files inside the project root. Merge overrides by key and replace lists in full. Display references as data. Do not load prompt contents, resolve named checks or require the configured tools. Do not infer completion, readiness or approval from configuration.

[Idea](../../idea-mvp.md#success-criteria) → [VIS-03](../../spec-mvp.md#project-and-task-visibility) → [Execution plan](../../execution-plans/mvp/01-project-status.toml)
