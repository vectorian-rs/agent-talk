# MVP implementation review

**Server MVP incomplete.** The server validates loopback requests and runs registered commands. Partial means an existing test covers only part of the scenario.

The [contract tests](../test/contracts_test.exs) preview the documented tasks and validate sample review reports, not hub enforcement. The scenarios below test server behavior. The proposed [rebuild test](research/agent-workflows.md#the-rebuild-test) measures delivery time and cost separately.

## Product status

The [CLI](hub.md) supports activation, preview, execution, status and cancellation. The browser supports a dashboard, local review, all registered projects and [draft authoring](implementation/p2-planning-workspace.md). Browser execution is not mounted. Named file retention is not Git integration. A verified attempt is not a specification review.

For P2 and P3, test direct navigation, normal use and refusal through the loopback server. Switch among registered projects without signing in. Try an unknown project, a mismatched attempt and a forged submission. Prove rejected requests leave Git and execution state unchanged. Record the tested revision and evidence before marking a feature complete.

## Findings

| Scenario | Status | Current evidence and remaining gaps |
|---|---|---|
| R1.S1 | Covered | [Hub tests](../test/hub_test.exs) preview without admission, close the submitting CLI while a synthetic Pi command waits and read the approved final answer from another CLI after a Store restart. |
| R1.S2 | Covered | [Registration](../test/config_test.exs), [CLI](../test/cli_test.exs) and hub tests check loopback access, pins, overrides, duplicate races, lost responses, conflicts and capacity. |
| R1.S3 | Partial | [Project tests](../test/project_test.exs) cover checkout identity, validated activation, replacement, status and SQLite restart. They also check pinned execution, explicit verified handoff, target changes and stale approvals. They reject missing references and expired local evidence. External artifact review remains manual. |
| R2.S1 | Covered | Hub tests check exit 7, launch refusal, cancellation racing completion, timeout, worker crash, process-group cleanup and Store restart without relaunch. They check that new work stays blocked during cleanup and after loss of the group owner. Hard host failure remains untested. |
| R2.S2 | Covered | [Pi tests](../test/pi_test.exs) cover reader accounting. Hub fixtures cover stderr, malformed records, early stdin closure, parser death and a failed summary write. See [slow storage measurements](instrumentation.md#reader-measurement) and [local trace checks](#local-trace-checks). Production budgets remain open. |
| R3.S1 | Partial | [Prompt tests](../test/prompts_test.exs) cover replay. [Hub tests](../test/hub_test.exs) cover persistence and sequential assessment. In a [planned task test](../test/project_test.exs), exactly one of two concurrent CLI assessments succeeds. The combined two-project scenario remains open. |
| R3.S2 | Partial | [Local results](hub.md#retain-private-results) cover approved task input, stdin, answers, named changes and independent checks. Evaluation cases, scores, feedback and split enforcement remain open. |
| R4.S1 | Partial | [Dashboard tests](../test/dashboard_test.exs) cover loopback navigation, local assets, summary totals, escaping, filters and pagination. [Hub tests](../test/hub_test.exs) check active work and hidden identifiers. [Project tests](../test/project_test.exs) exercise the real CLI and loopback review forms, direct access without cookies, cross-site rejection, escaped content, missing files and a single immutable decision. Browser history and accessibility checks remain open. |
| R4.S2 | Verified locally | [Planning tests](../test/planning_test.exs) and a script-free Brave check followed [prompt execution history](implementation/p2-planning-workspace.md#worked-example-prompt-execution-history) from missing R4 to T3 and back, before export and after activation. The blocked task remained readable without running it. |

## Baseline checks

Run these checks in the Agent Talk checkout:

~~~sh
mix format --check-formatted
mix compile --warnings-as-errors
mix test --warnings-as-errors --seed 27
mix hex.audit
~~~

### Project navigation (P1)

[Loopback tests](../test/project_test.exs) use [local browsing](hub.md#browse-projects-locally) and the CLI. Two registrations include one without a plan. The tests distinguish unassessed exit 0, independent verification, missing bindings and expired evidence. They check stale task sets and replacement commits, escaped markup, unknown registrations, origin/host/peer checks, rejected writes and unchanged attempts and Git state.

A separate Brave check with JavaScript disabled exercised cookie-free direct navigation, keyboard focus and activation, project selection, back/forward and widths from 320 to 1280 pixels. This does not close general accessibility or release gates.

### Local result checks

Two separate hub processes used the same temporary configuration and SQLite database. After restart the standalone CLI retrieved the submitted task, exact stdin, matching command output, independent checks and decision. The command was the example `/bin/cat` profile, not a model.

The project fixture checks the structured report separately from the changed files. It leaves the registered checkout clean. The dependent task receives references only. The hub fixture checks altered, missing and expired files, revoked access, oversized output, interrupted writes and a full storage budget. It verifies that failed metadata writes release unpublished files and that undeletable entries do not block later expiry batches. Private markers stay out of the public dashboard, SQLite and captured traces. Private review shows approved answers, named changes and checks only after sign-in.

### Local trace checks

The [hub tests](../test/hub_test.exs) capture OTLP/HTTP JSON on loopback. They check trace and parent IDs, receipt times, status, usage, missing counts, reported cost, tool errors, a later decision and private markers. Two test workers hold both export slots until released. The next attempt still finishes without queuing a trace. A later assessment exports normally.

On OTP 28.4.1, losing the second reply previously caused three POSTs for two exports. With connection reuse disabled, four exports produced four POSTs: success, lost reply after reading the body, redirect and 503 with Retry-After. The agent span reports 0, 2 and 0.125 as doubles. Missing cost omits currency too. Token counts remain signed 64-bit integers; an overflowing input total is absent. Stopping the collector or export supervisor does not change the stored exit, assessment, lookup or launch count.

A separate loopback check decoded the five synthetic spans with OpenTelemetry Collector's Go `ptraceotlp` v1.30.0. A temporary hub with the example registrations also sent two local requests for one CLI submission and assessment. No vendor received data. Delivery after a crash, sustained collector load and external forwarding are not verified.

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
| Preview `@plan`. Change the pin or add a task body to `/start`. | Preview created no attempt. Both requests returned 400. That baseline did not accept task text. |
| Start without credentials using an empty pin. Submit a client completion. | Both returned 200. Early assessment and repeated completion returned 400. |
| Read the attempt and request cancellation. | `/show` returned exit, manifest, model input status, outcome and Pi summary. `/cancel` returned 400. |
| Insert 100 more attempts across a second project. Finish half with exit 7. | The [snapshot](../lib/agent_talk/store.ex) returned the newest 100 rows. Both groups retained correct attempt and completion counts. |

## Implementation order

Follow the [implementation plan](implementation-plan.md). Check each change against its assigned scenarios.
The following gates apply to the server MVP. Keep any unverified gate open across sessions.

## Release gates

- Agree on submission latency, memory, output size and retention limits before acceptance testing.
- Measure 100 sequential submissions after warmup. Release each child after the CLI exits. Report CLI median, p95 and errors separately from execution time.
- Compare 100 MiB and 10 GiB streams under slow writes. Measure VM memory, queues, throughput and discarded records.
- Test direct links, back/forward navigation, empty states, narrow screens and keyboard use with scripts disabled. Check direct local access without a sign-in step and reject cross-origin changes.
- Check dashboard totals and p95 with 100 and 10,000 attempts. Exclude unfinished attempts from mean duration.
- Model two clients, cancellation, completion, restart and assessment in TLA+. Check the model and a broken guard with tla-checker.
- Replay the counterexample through HTTP. Confirm separate pin and assessment mutations fail their tests.
- Test invalid hosts, origins, extra fields, oversized requests and malformed JSON. Confirm refusals create no attempts.
- Compare generated prompt selections and SHA-256 digests with independent fixtures.
- Check private markers in logs, HTML, SQLite, artifacts and captured OTLP payloads against the retention policy.
- Get approval for one live Pi trial, its provider, model and budget. Verify the result independently.
- Record the final revision, scenario tests, measurements and unresolved failures. Review each public diff. Obtain owner approval before each merge.
