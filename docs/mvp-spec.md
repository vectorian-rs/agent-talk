# Agent Talk MVP specification

This specification defines the server MVP. The [product roadmap](implementation-plan.md#product-roadmap) distinguishes proposed features from the current server contract.
See the [implementation review](mvp-verification.md) for current behavior.

The [product workflow](design.md) separates task review, specification review and release approval. The hub only records the decision on a finished attempt, called an *assessment* (`assess`: `verified` or `failed`). It does not consume [review reports](contracts.md#review), enforce domain checks, record UPDATE or deploy.

One operator submits one task from any project, closes the CLI and checks the result later.
The server launches each accepted task at most once. The operator can compare attempts and recover approved evaluation evidence without Honeycomb.

## Architecture

Use one application with a persistent local server for all registered projects.

~~~mermaid
flowchart LR
  CLI <-->|Authenticated HTTP| API
  subgraph Server[Agent Talk server]
    API -->|Launch| Worker[Supervised worker]
    API <-->|Attempts and assessments| SQLite
    Worker -->|Status and usage| SQLite
    Worker -->|Approved content| Artifacts[Local artifacts]
    Artifacts -->|Authorized retrieval| API
    SQLite --> UI[Dashboard and private review]
  end
  Catalog[Prompt catalog and project settings] --> API
  Worker -->|Task on stdin| Child[Pi or registered command]
  Child -->|stdout, stderr and exit| Worker
  Worker -->|OpenTelemetry| Honeycomb
  UI --> Browser
~~~

| Component | Responsibility |
|---|---|
| CLI | Read user input, call the API and print the response. Never start a harness or parse its output. |
| API | Authenticate, validate, resolve prompts, persist attempts and supervise workers. Only the server records execution results. |
| UI | Render public summaries. Require a separate reviewer session for results, independent checks and decisions. |

## R1. Submit and control one attempt

Bind to `127.0.0.1:4737`. Reject foreign hosts and browser origins on API requests. Require a local credential for every API operation.
Keep the API credential outside Git, command arguments, child environments and telemetry. By default expose only non-sensitive summaries without browser authentication. See R4 for the local development opt-in.

Register each project once on the server. Map its opaque ID to a trusted directory and permitted execution profiles.
For [planned tasks](tasks.md#runtask-contract), register project targets, stacks and tools once. Resolve one task per explicit request.
An execution profile fixes the executable, arguments, permitted environment, harness settings, timeout and retention policy.
A [prompt profile](prompts.md#profiles) selects instructions. Enforce tool permissions in the harness or runtime.
Reject executable paths, arguments, environment overrides, working directories and unknown fields from clients. Bound request size before decoding.

### Proposed interface

| CLI action | API operation | Input → result |
|---|---|---|
| `compose` | `POST /compose` | Prompt selection → ordered files, policy, rendered prompt and SHA-256 digest. Create no attempt. |
| `track` | `POST /start` | Project, task ID, execution profile and request ID → attempt ID. Require no prompt, Pi or provider. |
| `run` | `POST /start` | Same identifiers, prompt selection, reviewed digest and nonblank UTF-8 task → attempt ID. |
| `activate` | `POST /tasks/activate` | Inferred project and checkout → validate and activate the owner-configured set. |
| `status` | `POST /tasks/status` | Inferred project and checkout → active plan revision and ordered task progress. Read only. |
| `preview` | `POST /tasks/preview` | Inferred project and checkout, task ID → one resolved task and review pins. Create no attempt. |
| `run-task` | `POST /tasks/run` | Same selection, reviewed pins and request ID → attempt ID. Never dispatch other tasks. |
| `review` | `POST /review-code` | Empty JSON object → one short-lived sign-in code. Revoke any previous code or reviewer session. |
| `show` | `GET /attempts/{id}` | Attempt ID → state, execution details, assessment and available output or its absence reason. |
| `cancel` | `POST /cancel` | Attempt ID → cancellation status. Stop only that attempt's process group. |
| `evidence` | `POST /evidence` | Finished attempt ID and independent observations → evidence reference, not a decision. |
| `assess` | `POST /assess` | Finished attempt ID, decision and paired result/evidence references when required → one immutable assessment. |

For `run`, verify the reviewed digest before launch. Use the same verified bytes for preview, execution and [replay](prompts.md#replay-a-composition).
Send the prompt, `\n# Task\n\n` and task through stdin. Append LF only when absent.
Persist the `accepted` attempt before launch. Return HTTP 202 and its ID without waiting for the child. CLI success means acceptance.
Deduplicate identical submissions by request ID. Reject changed content under the same ID. Give each manual retry new request and attempt IDs.
Allow one active attempt initially. Refuse excess work before launch. Never retry a task automatically.

Example: the operator registers project `p1` with a `pi-plan` execution profile. It runs Pi without tools or session history.
The operator previews `@plan` and submits its digest with a task. The CLI prints the attempt ID and exits.
The server records usage and exit status. With answer retention enabled, `show` returns the proposed execution plan for independent assessment. It does not activate the plan.

### Planned-task API

These are authenticated server operations, not the local `mix plan.preview` command.
Use the [four contracts](contracts.md) for the meaning of each object and the [v1 task format](tasks.md#read-a-task-file) for files. A Git commit supplies definitions, never progress or authority. The owner activates an explicit ordered set at a reviewed commit; do not infer it from a branch or directory scan.
SQLite is the sole source of truth for the active plan and progress. Each project has at most one active plan. The server links attempts to an immutable plan revision and task ID so replacing a plan never carries progress over by task label alone.
Clients and agents read state only through the authenticated API. Never read or write a repository state file. Keep approvals and input bindings outside agent write access.

#### Project discovery

Run these commands anywhere inside the project's Git worktree. There is no project or plan argument.
On each invocation, locate the current worktree root (`git rev-parse --show-toplevel`) and read only its `agent-talk.toml`:

~~~toml
project_id = "p1"
~~~

Require one opaque registered ID. Reject a missing, symlinked or malformed file and unknown fields. Never search outside the worktree or fall back to another project.
The CLI sends `project_id` and `root_digest` (SHA-256 of the canonical absolute root path bytes, without a trailing newline). The server compares the digest with the registered directory for that ID before returning status, previewing a task or admitting a run. This catches a copied file or a different checkout; it does not authorize execution. Use only the server's registered directory, credentials and execution policy.

#### Requests

`agent-talk status` sends only the inferred project fields. Return the active plan revision and ordered task IDs with their dependencies, attempt IDs, execution states, exit codes and assessments. Report no active plan explicitly. A successful exit alone never marks a task verified. Reading status never starts work.

1. `agent-talk preview TASK` sends the inferred project fields plus `task_id`. Resolve the [selected task](tasks.md#runtask-contract) and its explicit dependencies on the server. Return the selected task, target, resolved input references, prompt and manifest, execution profile, effective permissions and the two pins below. Preview neither grants authority nor starts work.
2. `agent-talk run-task TASK --prompt-pin DIGEST --task-pin PIN --request-id ID` sends the same selection plus `prompt_pin`, `task_pin` and `request_id`. Reject client-supplied task text, selections, paths, input bindings and approvals. Apply the same deduplication, capacity, stdin and HTTP 202 rules as `run`. Return the original attempt ID on identical retries without re-executing.
3. For a new request, resolve again, compare both pins and verify authority before admission. On mismatch, missing evidence or absent authority, create no attempt and launch nothing. Launch only the checked snapshot, with the selected task and resolved references, never the rest of the plan. Restrict planned-only execution profiles to this route; standalone `run` and `track` cannot bypass approval.

| Identity | What it binds |
|---|---|
| Prompt pin | SHA-256 of the rendered public instructions. Excludes task data. Two release targets can share this pin. |
| Task pin | Project-keyed HMAC-SHA-256 of a versioned, unambiguous encoding of project, specification, plan and settings revisions, task ID and content, target, source revision, ordered dependency bindings, prompt manifest and execution profile revision. A different input attempt changes this pin. |
| Approval | Owner record binding the task pin to the permitted action, execution profile, effective permissions, target and applicable candidate revision or artifact digest. Record the approval ID with the attempt. Neither pin is a grant. |

Require separate release authority for the exact artifact and target. Merge approval or a successful assessment never grants it.

## R2. Run and observe the task on the server

Move `accepted` attempts to `running` on launch. Reject client completion reports. Record exactly one terminal state:

| State | Meaning |
|---|---|
| `finished` | The child exited. Record its exit status, including nonzero values. |
| `launch_failed` | The worker could not start the configured command. |
| `cancelled` or `timed_out` | The worker stopped the command group on request or deadline. |
| `interrupted` | The worker or server stopped before it could confirm completion. Reconcile unfinished records on restart. |

Start each command in its registered project directory. Start Pi with a fresh session and JSONL output.
Keep the worker independent of the HTTP connection and CLI lifetime.
Clean up child processes on failure. Never restart a task after a crash. Keep unknown results unset.
Drain stdout and stderr separately and concurrently. Treat plain command output as bytes. Parse only Pi stdout as JSONL.
Apply the [reader limits](instrumentation.md): 16 KiB reads, 1 MiB per record and bounded queues, writes and retained output.
Count assistant usage once per completion. Flag lost data. Keep draining both pipes if parsing or storage fails.
Preserve available exit status even when collection fails.

### Honeycomb via OpenTelemetry

Create one trace per attempt. Link its trace ID to SQLite. Use [GenAI conventions](https://github.com/open-telemetry/semantic-conventions-genai/tree/main/docs/gen-ai) for observed operations.

| Signal | Allowlisted fields |
|---|---|
| Attempt span | Opaque IDs, stage (prompt group or `track`, not task category), prompt digest, duration, state, exit code, completeness and error category |
| Agent and tool spans | Harness version, observed operation, approved tool name, duration and outcome |
| Observed inference | Provider, model, input tokens, output tokens, cache reads, cache writes and reported cost with currency |
| Assessment event | Attempt ID, decision and numeric score when available |

Use `gen_ai.operation.name`, `gen_ai.provider.name`, `gen_ai.response.model`, `gen_ai.usage.*` and `error.type` when known.
Use `agent_talk.*` for attempt fields. Report aggregate usage when request boundaries remain unknown. Never infer model calls from message counts.
Keep identifiers off metric dimensions. Exclude payloads, paths, credentials, raw errors and feedback from telemetry, logs and public HTML.
Bound exporter retries. Export failure must leave local execution, assessment and retrieval available.

## R3. Keep local evidence for verification and GEPA

Use SQLite as the authoritative history. Link records by attempt ID. Keep approved private [artifacts](contracts.md#artifacts) in restricted local files. The table includes release and evaluation requirements beyond the minimal workflow.

| Record | Minimum fields |
|---|---|
| Attempt | Request ID, project, plan revision if planned, task ID, agent, revision, retry link, trace ID, timestamps, state, exit and completeness |
| Assessment | One finished attempt, independent decision and paired result/evidence references when required |
| Manifest | Ordered immutable Markdown paths, catalog digest, renderer, composition digest, permissions, harness version, model and settings |
| Input identity | Ordered instruction fingerprints, exact stdin fingerprint and observed request fingerprints per turn. Mark unavailable context unknown. |
| Activity | Ordered turns and tool calls, durations, usage, reported cost, errors and discarded record counts. Keep missing values null. |
| Approved artifacts | Task, exact stdin, final answer or command output, named file changes and independent check evidence. Record type, digest, location and expiry. |
| Evaluation | Case ID, dataset split, fixture revision, expected result, rubric version, evaluator, criteria, score, feedback and evidence references |

Default to metadata only. Require project approval, size limits and expiry before retaining private content, including retrievable answers.
Use project-keyed HMAC-SHA-256 for private fingerprints. Never store raw JSONL, raw stderr, credentials or private reasoning.
Use [input identity rules](instrumentation.md#input-identity). Reconstruct public prompts from retained files. Never substitute newer versions.
Delete expired content.
Record `verified` or `failed` once after `finished`. Never infer acceptance from exit or stream completeness. Show assessment coverage separately from exit counts.

For [GEPA](gepa.md), recover the candidate text, case input, generated result, numeric score and actionable feedback from local evidence.
Score all required checks passing as 1 and demonstrated failure as 0. Leave infrastructure failures and missing evidence unscored.
Exclude incomplete cases from export. Keep validation and test cases out of reflection. Require approval before any GEPA export.

## R4. Inspect work and review results

Serve complete HTML pages from the same loopback hub. Use [Plug, EEx and local CSS](implementation/05a-dashboard.md#stack-decision).
Navigation, filters and pagination must work by URL with scripts disabled and no external network access.

- Show active attempts, the newest 100 attempts and totals by project, profile, stage and prompt digest. Show duration, exit and assessment separately. Exclude unfinished attempts from mean duration.
- Allow only existing non-sensitive summary fields on the public dashboard and attempts pages. Never put task labels, attempt IDs, private text or credentials in those pages.
- Local development exception: an explicit `"local_browsing": true` on a registration makes its approved specification, pinned plan, task IDs and targets, dependencies, execution and verification summaries readable on loopback without signing in. Default to off. Reject writes and unknown or disabled projects. Never show prompts, task bodies, credentials, artifacts or reference values. This grants no other action. Revoke by changing the registration and restarting the hub.
- The operator explicitly opens review access with the authenticated CLI. Exchange a short-lived, single-use code for one revocable local session. Never send the API credential to the browser. Require an exact same-origin POST and a session-bound form token for changes after sign-in. No credentials in URLs.
- Private review may show attempt labels, state, exit, diagnostics, approved output, named changes and independent evidence. Revalidate permission and expiry on every read. Escape all content. Never render task bodies, stdin, private instructions or raw streams.
- Allow only explicit independent checks and one irreversible decision through the existing assessment rules. Browser access grants no API, execution, cancellation, approval or deployment authority. Keep submission on the CLI for this increment.

### Proposed project access

Local browsing (P1) grants none of the actions below. These are requirements for [P2 and P3](implementation-plan.md#parallel-development), **not permissions granted by this specification or the current review session**. Before enabling each feature, review its authorization change separately. Keep the public pages and review permissions unchanged.

| Feature | Narrowest proposed access | Must refuse |
|---|---|---|
| P2 Planning | Edit and export drafts for an authorized project. | Changing the registered checkout, committing, activating, approving or running a plan. |
| P3 Execution | Inspect a permitted preview and attempt. Require separate authority to submit or cancel. | Unapproved tasks, stale pins, wrong-project attempts and client-supplied commands or policy. |

Require explicit, short-lived, revocable access. Check the project and action on every request. Deny by default. Never expose secrets, private prompts, raw stdin or retained task bodies. Draft export covers only the operator’s proposed definitions. GET never mutates state. Protect every change with the same origin and form checks as private review. No browser scope can approve, deploy or grant general API access.

#### Project grants for owner review

Bind a project session to explicit (registered project, action) pairs on the server. Never combine a list of projects with a list of actions: a user who can draft for A and preview tasks in B must not be able to draft for B. Recheck expiry, revocation and registration on each request. A route ID selects a resource; it does not grant access. Reject an unknown or unauthorized project without revealing which it is.

| Action | Permitted operation only |
|---|---|
| Draft authoring | Refine, validate and explicitly export the operator's draft for that project. |
| Task preview | Show a safe summary of one activated task. Do not return the CLI preview payload. |
| Attempt read | Show state, exit and independent decision for a matching planned attempt. |
| Submit | Request one approved task with both reviewed pins and a request ID. |
| Cancel | Request cancellation of one matching active planned attempt. |

No row implies another. Require preview and submit for the run form, and attempt read and cancel for the cancellation form. Recheck on POST even if the form was valid when rendered. After submission, show a receipt without attempt details unless attempt read is also granted. Test revocation between rendering and submission, and different grants on two projects in the same session. A review cookie alone must fail every row.

## Acceptance scenarios

| ID | Exercise | Required result |
|---|---|---|
| R1.S1 | Preview, submit a pinned Pi fixture and close the CLI while the child waits. | Preview creates no attempt. Another CLI reads the same ID and final answer after release under approved retention. |
| R1.S2 | Try invalid credentials, unknown profiles, command overrides, stale pins, duplicates and concurrent submissions. | Refusals launch nothing. Identical request IDs return one attempt. Conflicting requests and excess work fail. |
| R1.S3 | Preview B1 from the repo root and run it from a subdirectory. Try a missing or mismatched `agent-talk.toml`. Restart the server, read `status` and request B2 separately with B1 as input. Change settings, pins, target or bound attempt; omit evidence or approval. | Resolve the same project and recover progress from SQLite without a state file. Launch only B1 until B2 is explicitly requested with valid bindings. Reject every invalid submission without creating an attempt, including a target change with the same prompt pin. |
| R2.S1 | Run a plain command without Pi. Cancel another, trigger a timeout and restart during execution. | Preserve exit 7. Stop each affected group. Record each terminal state once. Launch no replacements. |
| R2.S2 | Stream split, duplicate, malformed and oversized Pi records alongside stderr. Slow storage and disconnect Honeycomb. | Bound memory, drain both streams, preserve exit, flag loss and verify exported fields against a local collector. |
| R3.S1 | Run two projects, restart, replay one manifest and race two assessments. | Preserve history, match exact bytes, reject altered files and accept one decision. Show correct totals and newest 100. |
| R3.S2 | Evaluate passing, failing and incomplete synthetic cases with retention enabled and disabled. | Recover approved examples locally. Score 1, 0 or unset. Exclude private markers from exports and respect expiry. |
| R4.S1 | Open the overview and filtered history directly without scripts. Try protected routes before sign-in, after sign-in and after expiry. | Show accurate summaries and stable navigation. Restrict details to authorized sessions. Keep summaries public and private results session-only. Reject forged writes. Record one explicit assessment without changing execution state. |

## Scope and release

Follow the [implementation plan](implementation-plan.md). Require all acceptance scenarios, [release gates](mvp-verification.md#release-gates) and owner review before releasing the server MVP.
Defer automated GEPA, Parquet, LiveView, additional harness adapters and distributed scheduling. Never automate approval, deployment or candidate promotion.
