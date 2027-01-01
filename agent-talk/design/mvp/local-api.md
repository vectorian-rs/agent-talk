# Local API

A developer can start a task from the CLI and inspect the same attempt in the browser. Both clients need the same task IDs, available actions and reasons a task cannot start.

Serve the current project on loopback. The CLI uses HTTP and JSON. The server renders EEx from the same API functions without sending HTTP to itself. Clients format the result. They do not join records, infer readiness or select a different task.

## Identifiers

| Placeholder | Example | Meaning |
| --- | --- | --- |
| `:spec-id` | `mvp` | Directory under `agent-talk/execution-plans/`. |
| `:plan-id` | `pi-attempts` | Stable `[plan].id` within the spec. The filename prefix is not part of the ID. |
| `:attempt-id` | `42` | Positive integer assigned to one task execution in this project. A retry gets a new ID. |

A workflow ID and task ID select a configured task, for example `integrate` and `verify`. A plan uses a qualified task ID, for example `develop.implement`. Its first part identifies the workflow instance, not necessarily the reusable workflow name. A plan ID identifies a definition. A `plan_run_id` identifies one execution of it. Show the plan run ID on plan attempts and use it to inspect or continue the same run.

## Read one view

| HTTP | CLI after `mix agent_talk` | View |
| --- | --- | --- |
| `GET /api/project` | `status` | Settings, phases, workflows, tasks, recovery routes and named actions with their approval digests. Keep configuration readable without history or plans. |
| `GET /api/plans` | `plans` | Plans grouped by spec, with IDs, goals and blockers. Do not assemble inputs here. |
| `GET /api/plans/:spec-id/:plan-id` | `plan SPEC_ID PLAN_ID [PLAN_RUN_ID]` | Ordered tasks, dependencies, scope, blocked reasons, inputs and approval digests. With `?plan_run_id=42`, include progress, previous attempts and the next allowed action, if any. |
| `GET /api/attempts/:attempt-id` | `attempt ATTEMPT_ID` | One recorded attempt, its status, verdict, reason, timing, usage and evidence. For plan tasks include `spec`, `plan`, `plan_run_id` and the qualified task ID. |

For example, `GET /api/plans/mvp/pi-attempts` selects a plan. `GET /api/attempts/42` selects an execution. GET never starts work or creates history. A past result is not proof of readiness in a new run. Return only the data the view needs, not database rows or the full resolver state.

## Approve one task

`POST /api/run` accepts one of two JSON bodies:

- Named command: `{"workflow":"integrate","task":"verify","preview":"<digest>"}`. CLI: `run WORKFLOW_ID TASK_ID PREVIEW_DIGEST`.
- Plan task (agent or command): `{"spec":"mvp","plan":"local-api","task":"develop.implement","preview":"<digest>"}`. CLI: `run SPEC_ID PLAN_ID QUALIFIED_TASK_ID PREVIEW_DIGEST [PLAN_RUN_ID]`.

Omit `plan_run_id` for a new run. To continue, read that run’s plan view, inspect the next task and submit its digest with `"plan_run_id":42` in the plan body. Never silently substitute the latest run or refresh a stale approval. A retry is a new approval in the same run. The server supplies the recorded findings; clients cannot submit them.

Use the opaque digest from the displayed preview, not the input hash. Use `AgentTalk.API` for both HTTP and HTML. Delegate to the existing command and plan execution paths. Recheck the selection, worktree, prerequisites, run position and digest under the existing execution lock. Reject a blocked or stale request without creating an attempt. Keep the existing local Host and same-origin POST checks. Never accept a raw command or project path.

## Poll an approved task

A task can outlast an HTTP request. Send one approval with `Content-Type: application/json` and an `Origin` matching the server (for example, `http://127.0.0.1:4000`). Once the server commits the attempt and its UUID together, it returns `202 Accepted` with `{"uuid":"<uuid>"}` and `Location: /api/run/<uuid>`. The worker keeps the worktree lock through execution and evidence recording, even if the client disconnects.

Read `GET /api/run/:uuid` every two seconds while the response is `{"status":"NotYet"}`. On `{"status":"Done","attempt_id":42}`, stop polling and read `GET /api/attempts/42`. Done means evidence recording has finished, not that the task passed. Unknown handles return 404. If the approval response is lost, inspect history. Never resubmit automatically.

The browser redirects to the attempt as soon as it is recorded and refreshes the page while it is running. If the worker dies before recording a result, a monitor marks only that attempt interrupted. After a server restart, completed handles still resolve. If no worker holds the worktree lock, the server marks unfinished submissions interrupted with verdict `ERR`, without replaying them.

## Deferred acceptance

The following checks remain in the MVP but are not part of these three PRs:

- Discovery (VIS-01): once enablement is defined, list enabled projects A and B but not C in all three interfaces.
- Planning and review (RUN-01, REV-01–03): generate a plan, answer review questions and retrieve the approved Markdown.

Do not add placeholder endpoints. The existing browser history list stays available without a new JSON list route.
