# Typed inputs and outputs

[Project → Specification → Execution plan → Task → Attempt → Assessment](design.md). An artifact is an input, result or piece of evidence for **one attempt**. It is not another step.

| Operation | Input | Output |
|---|---|---|
| Identify | Registered project ID | `Project` |
| Specify | `Project` + user need | `Spec` with testable requirements |
| Prepare | `Spec` + reviewed source and settings | `ExecutionPlan` with ordered `Task[]` |
| Preview | Plan revision + task ID + selected dependency references | Rendered input, manifest, prompt pin and task pin; no attempt |
| Execute | One selected task + reviewed pins + matching authority + request ID | `Attempt` ID, then state, exit if known and permitted `Artifact[]` |
| Assess | Finished `Attempt` + exact result + independent checks | One `Assessment` or no decision |

[Workflow v1](../priv/schemas/workflow-v1.schema.json) defines the minimal **logical records** for planned work. Validate one JSON object at a time, or select a type such as `#/$defs/task`. The examples below follow one synthetic feature. They are **not** API bodies, a second task file format or a state file. See [current storage](#current-storage) before using the CLI.

## Project and specification

A project ID selects the registered checkout. Keep private directories, permissions and credentials out of these records.

~~~json
{"id":"web"}
~~~

Use the [OpenSpec requirement and scenario pattern](https://github.com/Fission-AI/OpenSpec/blob/3a369962f6b0345c59a553a38c7d1fe4ffe85aa0/schemas/spec-driven/schema.yaml). Name a durable capability. Give each rule a stable ID, one `must` statement and at least one observable **when → then** scenario. Include refusal cases. Resolve open choices before planning. No implementation instructions or OpenSpec tooling required.

~~~json
{
  "project": "web", "id": "sign-in",
  "requirements": [
    {"id": "R1", "must": "Opening a link must not consume it.", "scenarios": [
      {"when": "A scanner opens a valid link", "then": "No session starts and the link remains usable."}
    ]},
    {"id": "R2", "must": "Confirmation must sign the user in only once.", "scenarios": [
      {"when": "The user confirms after the scanner visit", "then": "One session starts."},
      {"when": "Another browser confirms the same link", "then": "No second session starts."}
    ]}
  ]
}
~~~

## Execution plan and tasks

The execution plan is an **ordered array of tasks** (`#/$defs/tasks`), not a scheduler. Review the array before activation. The activated record (`#/$defs/executionPlan`) adds project and spec IDs, the Git `commit` fixing the spec, source and definitions, and the `revision` assigned by the hub. A changed plan does not inherit progress by task ID.

~~~json
{
  "project": "web", "spec": "sign-in",
  "commit": "1111111111111111111111111111111111111111",
  "revision": "22222222222222222222222222222222",
  "tasks": [
    {
      "id": "OPEN", "requirements": ["R1"], "depends_on": [],
      "objective": "Render confirmation without consuming the link.",
      "context": ["lib/link.ex"], "deliverable": "changes",
      "check": "Open twice. Check for no session and an unused link."
    },
    {
      "id": "CONFIRM", "requirements": ["R2"], "depends_on": ["OPEN"],
      "objective": "Sign in once on confirmation.",
      "constraints": ["Consume the link atomically in the existing session store."],
      "context": ["lib/session.ex"], "deliverable": "changes",
      "check": "Confirm in two browsers after a scanner visit. Count sessions."
    }
  ]
}
~~~

One task names one deliverable: `changes` for code or `output` for an answer or report. `context` lists repository paths. `constraints` records technical decisions. Omit either if unnecessary. `check` tells a reviewer how to test the result; it is not an executable command. Verify that every requirement has a task and every scenario has a check. Use unique IDs within each list. Dependencies must point to earlier tasks in this revision.

## Attempt

~~~json
{"id":"33333333333333333333333333333333","revision":"22222222222222222222222222222222","task":"OPEN","state":"finished","exit":0}
~~~

The pair `(revision, task)` identifies the selected work. Each deliberate retry gets a new attempt ID. The server owns [state transitions](mvp-spec.md#r2-run-and-observe-the-task-on-the-server). Omit unknown exit codes. A finished process is not a verified result.

## Artifacts

The record describes availability, not the private bytes. Validate content separately: use `#/$defs/artifactText` for plain text, `#/$defs/changes` for decoded file changes and the linked v1 schemas for structured tasks and reports. `expires` is Unix time in seconds. For an available artifact the reference must match its kind, content and attempt. Never use an expired reference for a new handoff.

~~~json
{"attempt":"33333333333333333333333333333333","kind":"changes","status":"available","bytes":540,"expires":2000000000,"reference":"local:changes:aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa"}
~~~

~~~json
{"attempt":"33333333333333333333333333333333","kind":"evidence","status":"available","bytes":86,"expires":2000000000,"reference":"local:evidence:bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb"}
~~~

| Kind | Producer | Decoded content | Consumer |
|---|---|---|---|
| `task` | Hub | Selected [task v1](../priv/schemas/task-v1.schema.json) for planned work; text for plain `run` | Authorized inspection |
| `stdin` | Hub | Exact UTF-8 input, including instructions | Command; authorized replay checks |
| `output` | Command or agent | UTF-8 stdout or final reply; [report v1](../priv/schemas/report-v1.schema.json) if required | Reviewer |
| `changes` | Hub | [`#/$defs/changes`](../priv/schemas/workflow-v1.schema.json): array of `{path, file: {text, executable} or null}` | Reviewer comparing named files with the pinned commit |
| `evidence` | Independent reviewer | UTF-8 observations from checks on this candidate | Assessment |

A null file means deletion. A structured report contains `summary`, `evidence` and `untested`. A missing or malformed required report is incomplete. An empty list covers only configured paths. Unavailable content is not empty content. The [retention policy](hub.md#retain-private-results) defaults to metadata only, limits each approved artifact to 64 KiB and rechecks access, expiry and integrity on read. No raw streams of agent events, stderr, credentials or private reasoning. Never put private content in logs, traces or public pages.

## Assessment

~~~json
{
  "attempt": "33333333333333333333333333333333", "outcome": "verified",
  "output": "local:changes:aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa",
  "evidence": "local:evidence:bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb"
}
~~~

A reviewer checks the **actual result**. Record `verified` or `failed` once, only after `finished`. Missing evidence means no decision. The agent's report, even a [valid one](../examples/checkout/report.json), is not independent evidence. Verification is not deployment approval.

References travel together or not at all. Verifying a prerequisite requires both. Either reference can instead be an external SHA-256 digest; the reviewer must check that content. For each dependency, select one verified attempt of that task in the same revision. The hub passes references, never sibling tasks or copied changes. If required code is absent from the pinned source, stop and revise the plan.

## Current storage

- **Git:** [`agent-talk.toml`](mvp-spec.md#project-discovery), Markdown `.agent-talk/specs/<id>.md` and [v1 task files](tasks.md#read-a-task-file). The hub does not parse structured requirements. Express requirement links in acceptance criteria and the deliverable in the objective. Do not add logical fields to v1 JSON.
- **Private registration:** [`plan`](hub.md#activate-a-reviewed-plan) stores the reviewed commit, spec ID and ordered task IDs. Targets, tool requests, execution profiles, bindings and approvals stay subject to server policy. Prompts never grant permissions.
- **Hub:** [preview and admission](mvp-spec.md#requests) resolve pinned inputs and recheck dependencies. SQLite stores revision, progress, attempts and assessments. Access them through the authenticated API. Approved local artifact bytes live outside Git and SQLite.

JSON Schema checks one shape, not referential integrity, permissions, time, storage or decisions. Review coverage and traceability during planning. The server enforces admission, bindings and assessment rules. See the [task design research](research/task-format.md), [walkthrough](../WORKFLOW.md), [task rendering](tasks.md#preview-one-task-now) and [input identity](instrumentation.md#input-identity).
