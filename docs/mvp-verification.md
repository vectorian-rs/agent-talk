# MVP implementation review

**Blocked.** The [reviewed revision](https://github.com/vectorian-rs/agent-talk/commit/ccf1947e53b3416186a4f18cebd691d5fef43439) implements client execution.
No [MVP scenario](mvp-spec.md#acceptance-scenarios) passes end to end. Partial means an existing test covers only part of the scenario.

## Findings

| Scenario | Status | Evidence at the reviewed revision |
|---|---|---|
| R1.S1 | Missing | The [CLI](../lib/agent_talk/cli.ex) calls the runner and waits. The [server](../lib/agent_talk/application.ex) starts only storage and HTTP. |
| R1.S2 | Partial | [HTTP checks](../lib/agent_talk/web.ex) reject stale pins. The API accepts empty pins and unauthenticated starts and finishes. It lacks request deduplication. |
| R2.S1 | Partial | [CLI tests](../test/cli_test.exs) cover status and interrupts. The [runner](../lib/agent_talk/runner.ex) waits indefinitely. No server cancellation or recovery exists. |
| R2.S2 | Partial | [Pi tests](../test/pi_test.exs) cover accounting and framing. The client inherits stderr. [Dependencies](../mix.exs) include no OpenTelemetry exporter. |
| R3.S1 | Partial | [Prompt tests](../test/prompts_test.exs) cover replay. [Hub tests](../test/hub_test.exs) cover persistence and sequential assessment. Concurrent decisions remain untested. |
| R3.S2 | Missing | [SQLite](../lib/agent_talk/store.ex) stores attempts, manifests and summaries. It lacks artifacts, turns, cases, rubric scores and feedback. |

## Baseline checks

Run in the Agent Talk checkout after `mix deps.get`:

~~~sh
mix format --check-formatted
mix compile --warnings-as-errors
mix test --warnings-as-errors --seed 27
mix hex.audit
~~~

Formatting and compilation passed. ExUnit passed 35 tests. Hex reported no retired packages or security advisories.
The [README examples](../README.md#start-the-hub) produced three expected SQLite records in a clean checkout. The pinned input matched byte for byte.
These checks use synthetic data. They exercise the existing CLI contract. No provider or Honeycomb service participated.

Additional checks used [Plug.Test](../test/hub_test.exs) and an isolated in-memory store:

| Probe | Observed result |
|---|---|
| Preview `@plan`. Change the pin or add a task body to `/start`. | Preview created no attempt. Both requests returned 400. The API cannot receive task text yet. |
| Start without credentials using an empty pin. Submit a client completion. | Both returned 200. Early assessment and repeated completion returned 400. |
| Read the attempt and request cancellation. | `/show` returned exit, manifest, model input status, outcome and Pi summary. `/cancel` returned 400. |
| Insert 100 more attempts across a second project. Finish half with exit 7. | The [snapshot](../lib/agent_talk/store.ex) returned the newest 100 rows. Both groups retained correct attempt and completion counts. |

## Implementation order

| Order | Change | Evidence required before proceeding |
|---|---|---|
| 1 | Register projects and execution profiles. Authenticate the API. Check pins, request IDs and capacity. | R1.S2: prove refused requests leave history and launch counts unchanged. |
| 2 | Start temporary supervised workers. Replace CLI execution and remove client completion. | R2.S1: release a blocked command after CLI exit. Test group cleanup, restart and conflicting submissions. |
| 3 | Move the reader to workers. Capture stderr separately. Add bounded OpenTelemetry export. | R2.S2: inspect a local OTLP collector and inject storage, stream and exporter failures. |
| 4 | Persist approved evidence. Add retrieval, evaluation and dashboard coverage. | R1.S1, R3.S1 and R3.S2: retrieve the answer and replay retained fixtures offline. Verify privacy, deletion, score and dataset split. |

Use synthetic commands and Pi fixtures first. Enable private retention only after access and expiry checks pass.
Replace client execution tests with server boundary tests. Keep prompt, accounting and privacy regression coverage.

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
- Record the final revision, scenario tests, measurements and unresolved failures. Review the public diff and obtain owner approval before merge.
