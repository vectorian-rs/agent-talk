# MVP implementation review

**Server MVP incomplete.** Step 1 adds API authentication and a project registry. Execution still runs on the client.
No [MVP scenario](mvp-spec.md#acceptance-scenarios) passes end to end. Partial means an existing test covers only part of the scenario.

The scenarios below test the server. They do not tell us whether teams deliver software faster or at lower cost. The proposed [rebuild test](research/agent-workflows.md#the-rebuild-test) measures those product goals separately.

## Findings

| Scenario | Status | Current evidence and remaining gaps |
|---|---|---|
| R1.S1 | Missing | The [CLI](../lib/agent_talk/cli.ex) calls the runner and waits. The [server](../lib/agent_talk/application.ex) starts only storage and HTTP. |
| R1.S2 | Partial | [Configuration tests](../test/config_test.exs) cover invalid registrations and project-specific guidance. [Hub tests](../test/hub_test.exs) exercise the CLI and HTTP listener, including missing/wrong credentials, cross-project profiles, stale or absent pins, malformed requests and overrides. Refusals leave SQLite unchanged and launch nothing. Request deduplication, capacity and server launch remain open. |
| R1.S3 | Missing | No authenticated planned-task submission, input resolution or approval enforcement. |
| R2.S1 | Partial | [CLI tests](../test/cli_test.exs) cover status and interrupts. The [runner](../lib/agent_talk/runner.ex) waits indefinitely. No server cancellation or recovery exists. |
| R2.S2 | Partial | [Pi tests](../test/pi_test.exs) cover accounting and framing. The client inherits stderr. [Dependencies](../mix.exs) include no OpenTelemetry exporter. |
| R3.S1 | Partial | [Prompt tests](../test/prompts_test.exs) cover replay. [Hub tests](../test/hub_test.exs) cover persistence and sequential assessment. Concurrent decisions remain untested. |
| R3.S2 | Missing | [SQLite](../lib/agent_talk/store.ex) stores attempts, manifests and summaries. It lacks artifacts, turns, cases, rubric scores and feedback. |

## Baseline checks

Run these checks in the Agent Talk checkout:

~~~sh
mix format --check-formatted
mix compile --warnings-as-errors
mix test --warnings-as-errors --seed 27
mix hex.audit
~~~

### Step 1 checks

Formatting, compilation with warnings as errors, 57 tests (seed 27) and Hex audit passed. The pre-change interruption test timed out once, then passed in isolation and in the full step 1 suite.
An isolated startup without configuration failed before SQLite opened. With the [two-project example](hub.md#register-two-example-projects), the real CLI recorded exits 0 and 1 and a pinned run with byte-identical input, then retrieved and assessed the run. The temporary credential was absent from the hub log, dashboard, preview, command log and SQLite file. No model or telemetry service was used.

### Historical [client baseline](https://github.com/vectorian-rs/agent-talk/commit/ccf1947e53b3416186a4f18cebd691d5fef43439)

Before authentication, formatting and compilation passed. ExUnit passed 35 tests. Hex reported no retired packages or security advisories.
The [hub examples](hub.md#start-the-hub) produced three expected SQLite records in a clean checkout. The pinned input matched byte for byte.
These checks use synthetic data. They exercise the existing CLI contract. No provider or Honeycomb service participated.

Additional checks used [Plug.Test](../test/hub_test.exs) and an isolated in-memory store:

| Probe | Observed result |
|---|---|
| Preview `@plan`. Change the pin or add a task body to `/start`. | Preview created no attempt. Both requests returned 400. The API cannot receive task text yet. |
| Start without credentials using an empty pin. Submit a client completion. | Both returned 200. Early assessment and repeated completion returned 400. |
| Read the attempt and request cancellation. | `/show` returned exit, manifest, model input status, outcome and Pi summary. `/cancel` returned 400. |
| Insert 100 more attempts across a second project. Finish half with exit 7. | The [snapshot](../lib/agent_talk/store.ex) returned the newest 100 rows. Both groups retained correct attempt and completion counts. |

## Implementation order

Use the [five implementation prompts](implementation-plan.md) after the baseline merges. Check each change against its assigned scenarios.
The following gates apply to the server MVP. Keep any unverified gate open across sessions.

## Release gates

- Agree on submission latency, memory, output size and retention limits before acceptance testing.
- Measure 100 sequential submissions after warmup. Release each child after the CLI exits. Report CLI median, p95 and errors separately from execution time.
- Compare 100 MiB and 10 GiB streams under slow writes. Measure VM memory, queues, throughput and discarded records.
- Check dashboard totals and p95 with 100 and 10,000 attempts. Exclude unfinished attempts from mean duration.
- Model two clients, cancellation, completion, restart and assessment in TLA+. Check the model and a broken guard with tla-checker.
- Replay the counterexample through HTTP. Confirm separate pin and assessment mutations fail their tests.
- Test invalid hosts, origins, extra fields, oversized requests and malformed JSON. Confirm refusals create no attempts.
- Compare generated prompt selections and SHA-256 digests with independent fixtures.
- Check private markers in logs, HTML, SQLite, artifacts and captured OTLP payloads against the retention policy.
- Get approval for one live Pi trial, its provider, model and budget. Verify the result independently.
- Record the final revision, scenario tests, measurements and unresolved failures. Review each public diff. Obtain owner approval before each merge.
