# Typed inputs and outputs

[Project → Specification → Execution plan → Task → Attempt → Assessment](design.md) describes **where work belongs**. `category` says **why** we do it. `inputs` and `outputs` say **what** crosses the task boundary.

## Suggested types

This is a proposal, not ten new schemas or workflow steps. Plan, Build and Deploy remain task categories.

| Suggested type | Input | Output | Reuse |
|---|---|---|---|
| Project | Git repository | Project identity and context | Git |
| Specification | Request, project context | Requirements and scenarios | OpenSpec: MUST, WHEN, THEN |
| Execution Plan | Specification, codebase, constraints | Ordered `Task[]` | Spec Kit and Superpowers planning patterns |
| Task | Objective, context, dependencies | Typed inputs, expected result and checks | Agent Talk JSON Schema |
| Artifact | Task inputs | Code, document, schema, patch or PR | Native formats and Git |
| Attempt | Task, execution profile | Execution state and result references | Agent Talk hub |
| Review | Artifact, domain criteria | Findings and recommendations | Agent Skills guidance as Markdown prompts only |
| Evidence | Actual result, independent checks | Recorded observations | Agent Talk evidence records |
| Assessment | Task or specification, result, evidence | Verified or failed | Agent Talk assessment rules |
| Deployment | Verified release, target, owner approval | Running revision and deployment record | Existing deployment tools |

Use Markdown for human-authored documents, JSON Schema for structured records, Git for definitions and SQLite for execution state. A review report is an artifact, not an assessment. The [design comparison](design.md#where-the-design-comes-from) explains which practices we would reuse.

[Workflow v1](../priv/schemas/workflow-v1.schema.json) defines **logical records**. Validate each JSON example separately, or select a type such as `#/$defs/task`. These synthetic examples are **not** API bodies, new CLI files or execution state to commit. See [current storage](#current-storage) before using the CLI.

## Project and specification

A project represents a Git repository. Its ID selects the registered checkout. Keep private directories, permissions and credentials out of these records.

~~~json
{"id":"web"}
~~~

Before there is an execution plan, a **project-level Plan task** can produce the specification. It names the project, has no task dependencies and does not need existing requirements.

~~~json
{
  "project": "web", "id": "SPEC", "category": "plan", "depends_on": [],
  "objective": "Agree with the owner on what counts as using a sign-in link.",
  "inputs": {"brief": "request", "web": "repository"},
  "outputs": {"sign-in": "specification"},
  "check": "Ask the owner to walk through scanner visits, confirmation and reuse."
}
~~~

Use the [OpenSpec requirement and scenario pattern](https://github.com/Fission-AI/OpenSpec/blob/3a369962f6b0345c59a553a38c7d1fe4ffe85aa0/schemas/spec-driven/schema.yaml). Name a durable capability. Give each rule a stable ID, one `must` statement and at least one observable **when → then** scenario. Include refusal cases. Resolve open product choices with the owner before breaking down the work. No implementation instructions or OpenSpec tooling required.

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

A second project-level Plan task turns the reviewed specification into an **ordered array of tasks** (`#/$defs/tasks`). Inspect the code before writing it. A task may also be Plan work inside an existing execution plan, such as resolving a cost question for R2.

~~~json
{
  "project": "web", "id": "BREAKDOWN", "category": "plan", "depends_on": [],
  "objective": "Split sign-in into independently testable changes and an optional rollout to dev.",
  "inputs": {"sign-in": "specification", "web": "repository"},
  "outputs": {"delivery": "execution_plan"},
  "check": "Map every scenario to a check. Confirm both handlers agree on the route and session behavior."
}
~~~

### Decisions made during planning

The names below belong only to this sign-in example. The frontend task (`OPEN`) displays a form. The backend task (`CONFIRM`) handles submission. The infrastructure task (`PROXY`) defines how requests reach the app. A separate deployment task (`DEV`) changes the running development environment. These are not required tasks or categories.

In this example the repository already has a session store, CSRF protection, a test mailbox and a dev reverse proxy. Reuse them. Opening the link is read-only. The form posts to `/sign-in/confirm` with a token and CSRF field. The proxy must forward both routes unchanged. Only a successful atomic claim creates a session. No new service, production access or credentials. If these assumptions are false, stop and revise the plan.

Review the array first. The **activated** record (`#/$defs/executionPlan`) adds project and spec IDs, the Git `commit` fixing the spec, source and definitions, and the `revision` assigned by the hub. This example includes a separately authorized deployment; omit it when delivery ends at a patch.

~~~json
{
  "project": "web", "spec": "sign-in",
  "commit": "1111111111111111111111111111111111111111",
  "revision": "22222222222222222222222222222222",
  "tasks": [
    {
      "id": "OPEN", "category": "build", "requirements": ["R1"], "depends_on": [],
      "objective": "Show a confirmation form on GET /sign-in without signing the visitor in.",
      "inputs": {"R1": "requirement", "web": "repository"},
      "outputs": {"open_patch": "patch"},
      "context": ["lib/web/link.ex", "test/web/link_test.exs"],
      "constraints": [
        "Use the existing form helper. POST token and CSRF field to /sign-in/confirm.",
        "Do not claim the token, set a login cookie or log the URL."
      ],
      "check": "Run mix test test/web/link_test.exs. GET twice; expect two forms, no login session and an unused token.",
      "review": "Frontend: inspect the form action, method, accessible button and keyboard submission."
    },
    {
      "id": "CONFIRM", "category": "build", "requirements": ["R2"], "depends_on": [],
      "objective": "Create a session exactly once on POST /sign-in/confirm.",
      "inputs": {"R2": "requirement", "web": "repository"},
      "outputs": {"confirm_patch": "patch"},
      "context": ["lib/web/confirm.ex", "lib/session.ex", "test/web/confirm_test.exs"],
      "constraints": [
        "Use the existing CSRF check. Claim the token and create the session in one transaction.",
        "Return 303 to /account on success and 410 without a session on reuse."
      ],
      "check": "Run mix test test/web/confirm_test.exs. Submit twice concurrently with valid CSRF fields; expect one 303, one 410 and one session.",
      "review": "Backend: verify transaction rollback, replay refusal, concurrent claims and absence of tokens in logs."
    },
    {
      "id": "PROXY", "category": "build", "requirements": ["R1", "R2"], "depends_on": [],
      "objective": "Add the two sign-in routes to the dev proxy definition without applying it.",
      "inputs": {"R1": "requirement", "R2": "requirement", "web": "repository"},
      "outputs": {"proxy_config": "change_set"},
      "context": ["infra/dev/routes.conf", "test/infra/routes_test.exs"],
      "constraints": [
        "Forward GET /sign-in and POST /sign-in/confirm unchanged to the existing web upstream.",
        "Omit query strings and request bodies from logs. No new resources or production edits."
      ],
      "check": "Run mix test test/infra/routes_test.exs against a stub upstream. Expect both requests unchanged, no token in access logs and unrelated routes unchanged.",
      "review": "Infrastructure: inspect route precedence, logging, target isolation and the diff needed to revert."
    },
    {
      "id": "DEV", "category": "deploy", "target": "dev",
      "requirements": ["R1", "R2"], "depends_on": ["OPEN", "CONFIRM", "PROXY"],
      "objective": "Replace the running dev release with the approved sign-in candidate.",
      "inputs": {
        "open_patch": "patch", "confirm_patch": "patch", "proxy_config": "change_set",
        "candidate": "release", "verification": "spec_assessment", "approval": "owner_authorization"
      },
      "outputs": {"rollout": "deployment_record"},
      "constraints": [
        "Require a verified specification assessment and owner approval for this candidate and dev.",
        "Record the previous release. Stop on a revision mismatch; follow the approved recovery procedure."
      ],
      "check": "Read the live revision. Repeat scanner, first confirmation and replay checks with a dev account. Record observed results."
    }
  ]
}
~~~

### Reading a task

- **Category:** `plan` decides, `build` produces or reviews an artifact, `deploy` changes a running target. A category never authorizes execution.
- **Inputs and outputs:** maps of `name: type`. These are declarations, not contents, shell commands or live handles. Use project vocabulary such as `schema`, `markdown`, `code`, `pull_request`, `diff` or `patch`. Multiple files can form one result. Match each input to a reviewed external source or the named output of an earlier dependency with the same type.
- **Decisions:** `context` selects files. `constraints` carries the decisions and limits needed by this session. `requirements` links to acceptance scenarios. The `check` describes how to observe the result; the hub does not execute this text.
- **Review:** every Build task includes a domain-specific `review`. Simplify the change, rerun tests and review the exact final revision. Split out another task when its result needs independent acceptance, not for every tool call.
- **Order:** use unique IDs and earlier dependencies only. OPEN, CONFIRM and PROXY share an agreed interface and have independent tests. DEV checks all three results against the release manifest. The owner must separately integrate them, identify the resulting release and arrange its [specification assessment](#specification-assessment). No automatic assembly or deployment.

## Attempt

~~~json
{"id":"33333333333333333333333333333333","revision":"22222222222222222222222222222222","task":"OPEN","state":"finished","exit":0}
~~~

The pair `(revision, task)` identifies planned work. A standalone Plan attempt instead uses `(project, task)` and omits `revision`. Never supply both. Each deliberate retry gets a new attempt ID. The server owns [state transitions](mvp-spec.md#r2-run-and-observe-the-task-on-the-server). Omit unknown exit codes. A finished process is not a verified result.

## Artifacts

A **deliverable type** is not a storage kind. A patch might be represented by named `changes` or an external digest; a review report might be retained as `output`. The hub has five retention kinds regardless of task category. Each artifact record describes availability for one attempt, not the private bytes. Validate content separately: use `#/$defs/artifactText` for plain text, `#/$defs/changes` for decoded file changes and the linked v1 schemas for structured tasks and reports. `expires` is Unix time in seconds. For an available artifact the reference must match its kind, content and attempt. Never use an expired reference for a new handoff.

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

A **task assessment** checks the actual result of one attempt against its acceptance scenarios. Record `verified` or `failed` once, only after `finished`. Missing evidence means no decision. The agent's report, even a [valid one](../examples/checkout/report.json), is not independent evidence. Verification is not deployment approval.

References travel together or not at all. Verifying a prerequisite requires both. Either reference can instead be an external SHA-256 digest; the reviewer must check that content. For each dependency, select one verified attempt of that task in the same revision. The hub passes references, never sibling tasks or copied changes. If required code is absent from the pinned source, stop and revise the plan.

## Specification assessment

A separate reviewer checks the **integrated candidate** against the entire specification, not just individual patches or the sum of their assessments. In a disposable test environment, open a test link as a scanner, submit the rendered form as a user and repeat from another browser. Inspect actual sessions, not just response codes. Pin the spec by project, ID and Git commit. Identify the candidate and independent evidence by SHA-256 digest. The evidence records the scenario, expected and observed behavior, including failures. Leave incomplete work undecided.

~~~json
{
  "project": "web", "spec": "sign-in", "commit": "1111111111111111111111111111111111111111",
  "candidate": "cccccccccccccccccccccccccccccccccccccccccccccccccccccccccccccccc",
  "outcome": "failed",
  "evidence": "dddddddddddddddddddddddddddddddddddddddddddddddddddddddddddddddd"
}
~~~

Here the three isolated checks passed. In the integrated candidate, a scanner GET leaves the link usable (R1), but submitting the real form through the proxy returns 404 instead of starting a session (R2). **Do not deploy.** Return to Build for a fix or Plan if the requirement is wrong. Reassess the new candidate. Even a verified candidate needs separate owner approval for its exact digest and target.

## Current storage

- **Git:** [`agent-talk.toml`](mvp-spec.md#project-discovery), Markdown `.agent-talk/specs/<id>.md` and [v1 task files](tasks.md#read-a-task-file). The hub does not parse structured requirements or task categories. In v1, describe inputs and outputs in the objective and context, behavior in acceptance, and review in the check. Do not add logical fields to v1 JSON.
- **Private registration:** [`plan`](hub.md#activate-a-reviewed-plan) stores the reviewed commit, spec ID and ordered task IDs. Targets, tool requests, execution profiles, bindings and approvals stay subject to server policy. Prompts never grant permissions.
- **Hub:** [preview and admission](mvp-spec.md#requests) resolve pinned inputs and recheck dependencies. SQLite stores revision, progress, attempts and assessments. Access them through the authenticated API. Approved local artifact bytes live outside Git and SQLite.
- **Manual today:** a project-level planning session can produce Git documents before activation. Standalone `run` does not create structured project tasks. The hub's `assess` operation is attempt-only. Keep the integrated review with the release evidence; do not submit it as an attempt decision. Deploy through the authorized operator's procedure, not a planned hub profile.

JSON Schema checks one shape, not referential integrity, permissions, time, storage or decisions. Review coverage and traceability during planning. The server enforces admission, bindings and assessment rules. See the [task design research](research/task-format.md), [walkthrough](../WORKFLOW.md), [task rendering](tasks.md#preview-one-task-now) and [input identity](instrumentation.md#input-identity).
