# Inputs and outputs

[Follow the handoffs in the large diagram](delivery.svg) · [See the actual task files](tasks.md#read-a-task-file)

A **process** is work someone does. A **type** names what the work consumes or produces. A **file** is one way to store it. For example, planning turns a specification into an execution plan. The plan orders JSON task files. It is not another file format.

## Suggested types

These are useful names, not nine required schemas or steps. Review includes the decision.

| Type | Input | Output | Reuse |
|---|---|---|---|
| Project | Git repository | Registered identity and source context | Git |
| Specification | Request and project context | Requirements and scenarios | Markdown, OpenSpec conventions |
| Execution Plan | Specification, codebase and constraints | Ordered tasks with dependencies | Spec Kit and Superpowers planning practices |
| Task | Requirement and decisions | One objective, inputs, result and checks | [Task JSON v1](../priv/schemas/task-v1.schema.json) |
| Attempt | One approved task and execution profile | Run state and result references | Hub and SQLite |
| Artifact | Task inputs | Code, document, schema, patch or PR | Native formats and Git |
| Evidence | Actual result and independent checks | Expected and observed behavior | Check records |
| Review | Exact subject, criteria and evidence | Findings and one decision | Domain questions as [Markdown prompts](prompts.md#design-references) |
| Deployment | Passing candidate, target and explicit approval | Running revision and deployment record | Existing release tools |

## Project and specification

**Worked example: email sign-in.** The project is the `web` Git repository. The owner and planner resolve what counts as using a link. Write the result in `.agent-talk/specs/sign-in.md`. Use stable IDs and observable scenarios, not implementation instructions.

~~~markdown
# Sign in by email

R1. Opening a link MUST NOT consume it.
- WHEN a scanner opens a valid link, THEN no session starts and the link remains usable.

R2. Confirmation MUST sign the user in only once.
- WHEN the user confirms after the scanner visit, THEN one session starts.
- WHEN another browser confirms the same link, THEN no second session starts.
~~~

## Execution plan and tasks

### Decisions made during planning

Inspect the repository first. Here it already provides a session store, CSRF protection, a test mailbox and a dev proxy. Reuse them. The `GET /sign-in` request is read-only. The form posts a token and CSRF field to `/sign-in/confirm`. Claim the token and create the session atomically. No new service, production access or credentials. If these assumptions are wrong, revise the plan.

This **illustrative breakdown** isolates three changes to the same pinned source. Its names belong only to this example, not the [seven v1 tasks](../WORKFLOW.md#2-split-the-work-into-tasks). Each row has an independent test. A colon separates an output name from its type.

| Task | Inputs | Result | Independent check |
|---|---|---|---|
| OPEN · frontend | R1, existing form helper | `open_patch: patch` | Open twice. Inspect the action, method and keyboard submission. Expect no session. |
| CONFIRM · backend | R2, session store | `confirm_patch: patch` | Race two valid submissions. Expect one redirect, one refusal and one session. |
| PROXY · infrastructure | R1, R2, dev routes | `proxy_config: change_set` | Use a stub upstream. Check both routes and absence of tokens in logs. Do not apply. |
| DEV · optional deployment | All three reviewed results, integrated release, passing specification review and owner approval for dev | `rollout: deployment_record` | Check the live revision and repeat the scenarios. Stop on mismatch. |

### Reading a task

- **Inputs** name a reviewed external source or the matching output of an earlier dependency. For example, DEV checks `open_patch: patch` against the release manifest. A name and type do not transfer the file or grant access.
- **Output** names one independently checkable result. A patch can include both code and tests. The owner explicitly integrates passing changes into one identified candidate.
- **Checks** specify what to observe and which domain risks to inspect. In v1 put the inputs and expected result in the objective, paths in context, decisions in constraints, requirements in acceptance and review instructions in the check. Do not add logical fields to task files.

## Attempt

An attempt runs one task once. A retry has a new ID. The [server](mvp-spec.md#r2-run-and-observe-the-task-on-the-server) owns execution state. An exit code is not a review. For a dependency, select a verified attempt of the required task in the same revision, with both result and evidence references. A digest identifies content; it does not supply the content.

## Artifacts

A patch and a report are deliverables. The five **retention kinds** below describe what the hub captures, not what the task means.

| Kind | Producer | Decoded content | Consumer |
|---|---|---|---|
| `task` | Hub | Selected [task v1](../priv/schemas/task-v1.schema.json) for planned work; text for plain `run` | Authorized inspection |
| `stdin` | Hub | Exact UTF-8 input, including instructions | Command; authorized replay checks |
| `output` | Command or agent | UTF-8 stdout or final reply; [report v1](../priv/schemas/report-v1.schema.json) if required | Reviewer |
| `changes` | Hub | [`#/$defs/changes`](../priv/schemas/workflow-v1.schema.json): array of `{path, file: {text, executable} or null}` | Reviewer comparing named files with the pinned commit |
| `evidence` | Independent reviewer | UTF-8 observations from checks on this candidate | Review |

A null file means deletion. A structured report contains `summary`, `evidence` and `untested`. A missing or malformed required report is incomplete. An empty list covers only configured paths. Unavailable content is not empty content. The [retention policy](hub.md#retain-private-results) defaults to metadata only, limits each approved artifact to 64 KiB and rechecks access, expiry and integrity on read. No raw streams of agent events, stderr, credentials or private reasoning. Never put private content in logs, traces or public pages.

## Review

A completed review records **scope, subject, criteria, outcome, findings and evidence**. The scope determines the subject and allowed outcomes. Keep independent observations separate from the author's report. Without enough evidence, leave the decision open.

| Scope | Exact subject | Criteria | Example decision |
|---|---|---|---|
| Task | Attempt and resulting artifact | Task acceptance and domain checks | **UPDATE**: submit button cannot receive focus. After an explicit new attempt, **PASS** if the corrected form passes all checks. |
| Specification | Integrated candidate and pinned specification | Every required scenario | **FAIL**: the real form returns 404. **PASS** only when the combined revision satisfies the specification. |

### Specification review

Test the actual form through the proxy in a disposable environment. A scanner visit leaves the link usable (R1), but the POST returns 404 (R2). Each isolated test passed. The combined candidate failed. Record the observed failure, return the route defect to Build and review the changed candidate again. Return an ambiguous requirement to Plan. Never deploy a failed or undecided candidate. A pass still requires separate owner approval for release.

## Current storage

- **Git:** [project ID, specification and task files](tasks.md#where-files-live). The private [plan selection](hub.md#activate-a-reviewed-plan) fixes the commit, specification and task order. No task progress in Git.
- **Hub:** use the authenticated API for SQLite progress and attempt decisions. Approved artifact bytes live outside Git and SQLite. [Record one decision](hub.md#review-an-attempt) with `assess`: `verified` for a passing attempt, `failed` for demonstrated failure. There is no `UPDATE` value. Keep requested changes in the findings. A new attempt never alters the old decision.
- **Operator:** prepare the first specification and plan, integrate changes, keep the specification review with release evidence and use the authorized deployment procedure. No structured project-level Plan operation, specification review endpoint or automatic promotion.

<details>
<summary>Design reference: linked logical JSON examples (not task files or API requests)</summary>

The [workflow schema](../priv/schemas/workflow-v1.schema.json) checks one logical record at a time. The [example tests](../test/workflow_schema_test.exs) also check links between records. Neither grants authority or checks the actual evidence. The IDs and digests below are synthetic.

**Project → Plan task → specification.** A standalone Plan task belongs to the project and has no task dependencies.

~~~json
{"id":"web"}
~~~

~~~json
{
  "project": "web", "id": "SPEC", "category": "plan", "depends_on": [],
  "objective": "Agree with the owner on what counts as using a sign-in link.",
  "inputs": {"brief": "request", "web": "repository"},
  "outputs": {"sign-in": "specification"},
  "check": "Ask the owner to walk through scanner visits, confirmation and reuse."
}
~~~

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

**Specification → Plan task → execution plan.** The activated example adds the Git commit and plan revision to the ordered tasks. A Build task's `review` text specifies criteria, not a decision. DEV cannot run without a passing specification review and explicit authorization.

~~~json
{
  "project": "web", "id": "BREAKDOWN", "category": "plan", "depends_on": [],
  "objective": "Split sign-in into independently testable changes and an optional rollout to dev.",
  "inputs": {"sign-in": "specification", "web": "repository"},
  "outputs": {"delivery": "execution_plan"},
  "check": "Map every scenario to a check. Confirm both handlers agree on the route and session behavior."
}
~~~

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
        "candidate": "release", "verification": "review", "approval": "owner_authorization"
      },
      "outputs": {"rollout": "deployment_record"},
      "constraints": [
        "Require a PASS on the integrated candidate against this specification and owner approval for that exact release and dev.",
        "Record the previous release. Stop on a revision mismatch; follow the approved recovery procedure."
      ],
      "check": "Read the live revision. Repeat scanner, first confirmation and replay checks with a dev account. Record observed results."
    }
  ]
}
~~~

**Attempt → result and evidence.** A planned attempt names a revision; a standalone Plan attempt would name the project instead. Artifact expiry is Unix time in seconds. References must match their kinds.

~~~json
{"id":"33333333333333333333333333333333","revision":"22222222222222222222222222222222","task":"OPEN","state":"finished","exit":0}
~~~

~~~json
{"attempt":"33333333333333333333333333333333","kind":"changes","status":"available","bytes":540,"expires":2000000000,"reference":"local:changes:aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa"}
~~~

~~~json
{"attempt":"33333333333333333333333333333333","kind":"evidence","status":"available","bytes":86,"expires":2000000000,"reference":"local:evidence:bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb"}
~~~

**Two instances of Review.** The first covers one patch. The second covers the full release, identified by SHA-256, against the specification at the named Git commit. This failure blocks DEV.

~~~json
{
  "scope": "task",
  "subject": {"attempt": "33333333333333333333333333333333", "output": "local:changes:aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa"},
  "criteria": "R1: read-only GET and accessible confirmation form.",
  "outcome": "PASS",
  "findings": "Two GETs returned the form. No session started. Keyboard submission worked against the test handler.",
  "evidence": "local:evidence:bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb"
}
~~~

~~~json
{
  "scope": "specification",
  "subject": {
    "project": "web", "spec": "sign-in", "commit": "1111111111111111111111111111111111111111",
    "candidate": "cccccccccccccccccccccccccccccccccccccccccccccccccccccccccccccccc"
  },
  "criteria": "R1 and R2 through the dev proxy in a disposable test environment.",
  "outcome": "FAIL",
  "findings": "R1 passed. R2: the real form returned 404 instead of starting one session.",
  "evidence": "dddddddddddddddddddddddddddddddddddddddddddddddddddddddddddddddd"
}
~~~

</details>
