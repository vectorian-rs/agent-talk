# Four contracts

[Follow the handoffs](delivery.svg) or [walk through email sign-in](../WORKFLOW.md).

| Contract | Input → output | Format |
|---|---|---|
| Specification | Request and project context → observable requirements | Markdown |
| Execution Plan | Specification, code and constraints → ordered tasks | `Task[]` selected by ID, no new file |
| Task | Decisions and inputs → one result with checks | [Task JSON v1](../priv/schemas/task-v1.schema.json) |
| Review | Exact result, criteria and independent evidence → findings and decision | Proposed [Review JSON v1](../priv/schemas/review-v1.schema.json) for independent reports, not a hub request |

## Project and specification

The project is the Git repository. Write the behavior in `.agent-talk/specs/sign-in.md`. For example:

~~~markdown
R1. Opening a link MUST NOT consume it.
- WHEN a scanner opens a valid link, THEN no session starts and the link remains usable.

R2. Confirmation MUST sign the user in only once.
- WHEN the user confirms after the scanner visit, THEN one session starts.
- WHEN another browser confirms the same link, THEN no second session starts.
~~~

## Execution plan and tasks

Review the [ordered task list](../WORKFLOW.md#2-split-the-work-into-tasks). Each task prompt must match an exact Markdown path in the pinned catalog. Never substitute by short name. Check unique IDs and earlier dependencies with [preview](tasks.md#preview-one-task-now). Check by hand that every scenario has a task and that each required input exists in the expected format. A dependency passes references, **not code**. If source is missing, integrate the reviewed changes and plan against the new commit.

### Decisions made during planning

Before running [AUTH-4](tasks.md#read-a-task-file), expand its minimal example in `task_description`. For example:

| Field | What the planner supplies |
|---|---|
| Objective | Use the protected page (AUTH-1) and confirmation form (AUTH-3) to implement R2. Return one Git patch with tests. |
| Context | Paths to the account route, session store and form handler, verified against the pinned source. |
| Constraints | POST to `/sign-in/confirm` with token and CSRF fields. Claim the token and create the session atomically in the existing store. No new service. |
| Acceptance | One confirmation opens the right account. Reuse starts no session. |
| Check | Race two valid requests. Expect one redirect, one refusal and one session. Review transaction boundaries and confirm logs omit tokens. |

Keep these decisions independent of the model. In v1, the task also **requests** a harness, model and tools. Only the server can match a profile and enforce the owner's approval for the resolved inputs.

## Review

Resolve the attempt to the approved task and review instructions, or check the pinned specification against the candidate. Record independent observations or immutable evidence references. Without sufficient evidence, leave the decision open.

These examples use synthetic IDs: an attempt ID, SHA-256 digests for the artifact and specification, and a full Git commit ID. The schema checks shape. The reviewer must verify the references.

**Task review.** Request `UPDATE` with a concrete correction or `PASS` this result only. A changed artifact needs a new review.

~~~json
{
  "scope": "task",
  "subject": {
    "attempt": "33333333333333333333333333333333",
    "artifact": "aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa"
  },
  "outcome": "PASS",
  "findings": [],
  "evidence": [
    "R2: racing two confirmations directly against the handler gave one redirect and one refusal. Only the first browser saw its own account.",
    "One session persisted. The claim and session insert share a transaction. No token appeared in the logs."
  ]
}
~~~

### Specification review

Test the combined revision against every scenario. Even if AUTH-4 passes, the real form can fail through the proxy. `FAIL` blocks release. A `PASS` still needs separate owner approval for the exact release and target.

~~~json
{
  "scope": "specification",
  "subject": {
    "specification": "bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb",
    "candidate": "cccccccccccccccccccccccccccccccccccccccc"
  },
  "outcome": "FAIL",
  "findings": ["R2: confirmation through the proxy does not open the account."],
  "evidence": ["R1: scanner GET left the link usable. R2: form POST returned 404. The handler received no request."]
}
~~~

## Attempt

One explicit run creates an attempt in SQLite. An exit code is not a review. The [hub](hub.md#review-an-attempt) accepts one decision on a finished attempt: `verified` or `failed`. Verifying a prerequisite requires both output and evidence references in the same plan revision. Keep change requests and specification reviews outside this API.

## Artifacts

Use native files, Git patches and existing release tools. The hub's [five retention kinds](hub.md#retain-private-results) describe capture, not deliverable types. Named changes are not a full diff. An optional [agent report](../priv/schemas/report-v1.schema.json) contains `summary`, `evidence` and `untested`. It is not independent review.
