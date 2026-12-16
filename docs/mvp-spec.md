# Agent Talk MVP specification

This specification defines the server MVP. [PR #27](https://github.com/vectorian-rs/agent-talk/pull/27) supplies the client baseline and [implementation plan](implementation-plan.md).
See the [implementation review](mvp-verification.md) for current behavior.

One operator submits one task from any project, closes the CLI and checks the result later.
The server launches each accepted task at most once. The operator can compare attempts and recover approved evaluation evidence without Honeycomb.

## Architecture

Use one Elixir Mix project on a trusted workstation. Run one persistent server for all registered projects.

~~~mermaid
flowchart LR
  CLI <-->|Authenticated HTTP| API
  subgraph Server[Elixir server]
    API -->|Launch| Worker[Supervised worker]
    API <-->|Attempts and assessments| SQLite
    Worker -->|Status and usage| SQLite
    Worker -->|Approved content| Artifacts[Local artifacts]
    Artifacts -->|Authorized retrieval| API
    SQLite --> UI[Read-only dashboard]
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
| UI | Show active attempts, the latest 100 attempts and totals by project, agent, stage and prompt digest. |

## R1. Submit and control one attempt

Bind to `127.0.0.1:4737`. Reject foreign hosts and browser origins on API requests. Require a local credential for every API operation.
Keep the API credential outside Git, command arguments, child environments and telemetry. Expose only non-sensitive summaries on the dashboard.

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
| `show` | `GET /attempts/{id}` | Attempt ID → state, execution details, assessment and available output or its absence reason. |
| `cancel` | `POST /cancel` | Attempt ID → cancellation status. Stop only that attempt's process group. |
| `assess` | `POST /assess` | Finished attempt ID, decision, evidence reference and optional evaluation record → one immutable assessment. |

For `run`, verify the reviewed digest before launch. Use the same verified bytes for preview, execution and [replay](prompts.md#replay-a-composition).
Send the prompt, `\n# Task\n\n` and task through stdin. Append LF only when absent.
Persist the `accepted` attempt before launch. Return HTTP 202 and its ID without waiting for the child. CLI success means acceptance.
Deduplicate identical submissions by request ID. Reject changed content under the same ID. Give each manual retry new request and attempt IDs.
Allow one active attempt initially. Refuse excess work before launch. Never retry a task automatically.

Example: the operator registers project `p1` with a `pi-plan` execution profile. It runs Pi without tools or session history.
The operator previews `@plan` and submits its digest with a task. The CLI prints the attempt ID and exits.
The server records usage and exit status. With answer retention enabled, `show` returns the plan for independent assessment.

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
| Attempt span | Opaque IDs, stage, prompt digest, duration, state, exit code, completeness and error category |
| Agent and tool spans | Harness version, observed operation, approved tool name, duration and outcome |
| Observed inference | Provider, model, input tokens, output tokens, cache reads, cache writes and reported cost with currency |
| Assessment event | Attempt ID, decision and numeric score when available |

Use `gen_ai.operation.name`, `gen_ai.provider.name`, `gen_ai.response.model`, `gen_ai.usage.*` and `error.type` when known.
Use `agent_talk.*` for attempt fields. Report aggregate usage when request boundaries remain unknown. Never infer model calls from message counts.
Keep identifiers off metric dimensions. Exclude payloads, paths, credentials, raw errors and feedback from telemetry, logs and HTML.
Bound exporter retries. Export failure must leave local execution, assessment and retrieval available.

## R3. Keep local evidence for verification and GEPA

Use SQLite as the authoritative history. Link records by attempt ID. Keep approved large artifacts in restricted local files.

| Record | Minimum fields |
|---|---|
| Attempt | Request ID, project, task ID, agent, revision, retry link, trace ID, timestamps, state, exit, completeness and assessment |
| Manifest | Ordered immutable Markdown paths, catalog digest, renderer, composition digest, permissions, harness version, model and settings |
| Input identity | Ordered instruction fingerprints, exact stdin fingerprint and observed request fingerprints per turn. Mark unavailable context unknown. |
| Activity | Ordered turns and tool calls, durations, usage, reported cost, errors and discarded record counts. Keep missing values null. |
| Approved artifacts | Task, exact stdin, final answer or command output, relevant diff and check evidence. Record type, digest, location and expiry. |
| Evaluation | Case ID, dataset split, fixture revision, expected result, rubric version, evaluator, criteria, score, feedback and evidence references |

Default to metadata only. Require project approval, size limits and expiry before retaining private content, including retrievable answers.
Use project-keyed HMAC-SHA-256 for private fingerprints. Never store raw JSONL, raw stderr, credentials or private reasoning.
Use [input identity rules](instrumentation.md#input-identity). Reconstruct public prompts from retained files. Never substitute newer versions.
Delete expired content.
Record `verified` or `failed` once after `finished`. Never infer acceptance from exit or stream completeness. Show assessment coverage separately from exit counts.

For [GEPA](gepa.md), recover the candidate text, case input, generated result, numeric score and actionable feedback from local evidence.
Score all required checks passing as 1 and demonstrated failure as 0. Leave infrastructure failures and missing evidence unscored.
Exclude incomplete cases from export. Keep validation and test cases out of reflection. Require approval before any GEPA export.

## Acceptance scenarios

| ID | Exercise | Required result |
|---|---|---|
| R1.S1 | Preview, submit a pinned Pi fixture and close the CLI while the child waits. | Preview creates no attempt. Another CLI reads the same ID and final answer after release under approved retention. |
| R1.S2 | Try invalid credentials, unknown profiles, command overrides, stale pins, duplicates and concurrent submissions. | Refusals launch nothing. Identical request IDs return one attempt. Conflicting requests and excess work fail. |
| R2.S1 | Run a plain command without Pi. Cancel another, trigger a timeout and restart during execution. | Preserve exit 7. Stop each affected group. Record each terminal state once. Launch no replacements. |
| R2.S2 | Stream split, duplicate, malformed and oversized Pi records alongside stderr. Slow storage and disconnect Honeycomb. | Bound memory, drain both streams, preserve exit, flag loss and verify exported fields against a local collector. |
| R3.S1 | Run two projects, restart, replay one manifest and race two assessments. | Preserve history, match exact bytes, reject altered files and accept one decision. Show correct totals and newest 100. |
| R3.S2 | Evaluate passing, failing and incomplete synthetic cases with retention enabled and disabled. | Recover approved examples locally. Score 1, 0 or unset. Exclude private markers from exports and respect expiry. |

## Scope and release

Follow the [implementation plan](implementation-plan.md). Require all six scenarios, [release gates](mvp-verification.md#release-gates) and owner review before releasing the server MVP.
Defer automated GEPA, Parquet, LiveView, additional harness adapters and distributed scheduling. Never automate approval, deployment or candidate promotion.
