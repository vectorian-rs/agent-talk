# Execution measurements and traces

## Which changes improve delivery?

We want to compare the cost and time of meeting the same requirements across vendors, versions and dates. A faster model can cost more if it needs extra reviews. A new harness can reduce tool failures without changing the model. A planning prompt can prevent a defect that would otherwise appear after deployment.

To tell these effects apart, link the task and checks to the exact configuration, each attempt and the independent assessment. Change one component at a time when possible. Keep prices separate from usage. A price cut can reduce spend without changing how much work the agent does.

See the [comparison design](research/agent-workflows.md#a-comparison-agent-talk-should-support) for repeated trials, unknown model versions and approval criteria. These are goals. The reader below measures one command, not the full project or human review time.

## Would a new tool save work?

A trace describes one [attempt](contracts.md#attempt). Its `stage` label is the prompt group or `track`. It is neither the [task category](design.md#task-categories) nor progress through an execution plan. Do not count `deploy/` prompts as live deployments or verified attempts as verified specifications. The current Pi summary can tell us that a task took 20 tool calls. It cannot tell us whether the agent repeated the same search. It records the order, approved tool name, duration and outcome of observed calls up to the activity limit. Record the tool versions offered to the agent separately from the tools it used. Mark gaps as unknown. Do not retain arguments, file paths or results in these events.

Suppose many attempts contain `search → read → search → read`. That pattern suggests a question, not a diagnosis. Reproduce the task on a test repository. Check whether the agent is looking for a definition and its callers. Compare two changes separately:

- Replace the search command with a faster one. Does the same sequence finish sooner?
- Offer one lookup that returns the definition and callers. Does the agent need fewer calls and less context?

Count failures, returned bytes where available, model usage, time to verification and reviewer effort. Include the cost of maintaining a custom tool. Reject a change that hides errors, broadens access or weakens a check. See [what to test beyond prompts](research/agent-workflows.md#what-to-test-beyond-prompts).

## What the hub records today

The hub discards plain stdout by default and parses only [Pi stdout](hub.md#observe-a-pi-session) as JSONL. It reads up to 16 KiB at a time without waiting for a full block or EOF. Each stream has independent backpressure. Records over 1 MiB are discarded through the next newline. If a parser dies, its pipe keeps draining and its summary is incomplete.

The hub reads stderr separately for every command. The `diagnostics` field records byte and line counts, first and last observed byte times in milliseconds since the stderr reader started, completeness and fixed error categories. A final unterminated line counts. Empty streams have null times. Missing diagnostics mean no summary was saved. Categories are case-insensitive hints, not proof of failure. The hub never stores raw stderr. Answers stay out of metrics and traces. The owner can separately [retain approved results](hub.md#retain-private-results) for private review.

Use `agent-talk show ATTEMPT` to inspect the manifest, summary, process exit and assessment separately.
A composed attempt records the configuration filename, full SHA-256, renderer ID, ordered prompt paths and composition digest.
It also records the stage, profile and tool list.
Plain tracking has no prompt manifest beyond its stage and digest marker. Older attempts without details have no replay evidence.
The reader sums main assistant usage at message end. It ignores tool-internal usage, deltas and repeated turn summaries.
The harness supplies the cost estimate. Missing costs remain null. Use only non-sensitive provider and model identifiers.
The reader counts tool starts and reported failures. The summary includes up to 256 ordered turns and tool calls, with observed start and end times in Unix nanoseconds. These are receipt times, not provider timings. Only configured tool, model and provider names can appear. The version comes from registration. The summary excludes tool arguments and results.
The reader sets `complete` after settlement if the last turn has an assistant completion and no records were discarded. Unmatched operations, excess activity, lost collection or a failed summary write leave it incomplete.
Check task success and token coverage separately.
The hub admits one attempt with independent stdout and stderr readers. The owner controls retries.

The reader keeps one fingerprint of the last assistant message. It ignores identical repeated completions within that turn.
An agent, turn or assistant message start clears the fingerprint and the answer. Earlier usage remains in the totals.
Identical replies in distinct turns count separately. The reader cannot identify replayed turns without stable event IDs.

## Reading project history

[History](hub.md#prompt-execution-history) reads existing attempt records, not the current plan, catalog or profile. Unknown is not zero.

| Evidence | What it tells you | Limits |
|---|---|---|
| Project, attempt ID, task label, execution profile, UTC start, duration, state and exit | One submission and its command. Planned runs also identify the source commit and plan revision. | A standalone task label need not identify a Git task. Duration excludes review. |
| Public manifest | History derives the activity from the versioned activity path, not the stage. Each path includes a 12-digit file hash prefix. Review shows the recorded order, renderer, prompt profile and policy tools when present, catalog identity and full composition digest. | Full file hashes belong to the pinned catalog. Missing fields are not reconstructed. Private inputs are not part of this digest. |
| Execution settings and Pi summary | Registered harness version, planned model alias and configured Pi identifiers are distinct from observed provider and model. The table uses only the observed model. | A plain command may have no harness metadata. Details show the requested Pi thinking level when recorded. Actual reasoning effort, exact model build and final model request are not established. |
| Pi usage | Uncached input, output, cache reads and writes, reported USD estimate, message and tool counts, failures, discarded records and summary completeness. | Partial streams can undercount. Summary completeness does not guarantee usage coverage. Cost is not billing. Use the CLI for recorded turn and tool timings and stderr counts. |
| Review | Approved retained results, saved checks, reference sources and one optional independent decision. | Retention can expire. An assessment does not prove reviewer independence. The hub does not separately track delivery, PR creation, specification satisfaction or operator acceptance. |

## Trace an attempt

A trace connects timed operations called spans. Use it to answer questions such as “Did a failing tool delay this attempt?” SQLite remains the execution record. Traces are optional and can be missing.

1. Choose a trusted local [OpenTelemetry Collector](https://opentelemetry.io/docs/collector/configuration/) that accepts OTLP/HTTP JSON. For a local check, use a traces pipeline with only a local debug exporter. Check that the listener belongs to you. The loopback connection does not authenticate it.
2. In the [private hub configuration](hub.md#register-two-example-projects), add `"otlp_port": 4318` beside `token` and `projects`. Use the actual port. Restart the hub. It posts only to `http://127.0.0.1:PORT/v1/traces`. Remove the field and restart to disable export.
3. Run the [no-model example](hub.md#run-the-hub-and-cli). Use `agent-talk show ATTEMPT` to find `trace_id`. It is the same random 128-bit value as the SQLite attempt ID. Look for an `agent_talk.attempt` span with that ID. A later assessment adds an event on a separate child span. A decision does not change the process status or imply a numeric score.
4. Only after approval, configure the collector to [forward traces to Honeycomb](https://docs.honeycomb.io/send-data/otel-collector/). Select the account region and supply the ingest key as the collector's `x-honeycomb-team` header from its private secret store. Keep keys out of Git, the hub, command environments and logs. Review all processors and destinations. Do not enrich traces with host, user or file data.

For Pi, the agent span covers stream observation. Child spans show completed turns and tools, not inferred model requests. Only matching provider and model names and approved tool names can appear. Aggregate usage appears once on the agent span. GenAI input tokens include Pi's uncached input, cache reads and cache writes. Do not add the cache counts again. Missing components leave the total unknown. The Pi cost is a reported USD estimate, not a bill. The agent span uses `doubleValue` for every known cost, including zero. Unknown costs omit both cost and currency. Missing fields are omitted, not converted to zero.

The hub starts at most two export requests with no backlog, redirect or retry. It closes each connection to avoid replaying a POST when the collector loses a reply. It allows 250 ms to connect and one second per request. A full exporter drops the new trace batch. Delivery is not guaranteed, including during shutdown. Use `show` for the authoritative result. The hub never reruns a command to recover a trace.

## Reader measurement

The hub creates private named pipes (FIFOs) directly through the operating system. A Rust port reads each observed stream in a separate process. Each credit permits one FIFO read of at most 16 KiB. The port sends each result immediately as a length-prefixed packet, without waiting to fill the buffer or use the remaining credits. Elixir grants eight credits initially and four more after consuming four replies. That limits outstanding payload to 128 KiB per stream, excluding kernel buffers and parser state. A stalled parser slows only its own stream. On EOF the reader sends an empty packet and waits for acknowledgment so a late refill cannot race its exit.

Run `elixir --erl '+S 2:2' -S mix test bench/runners_test.exs`. Add `RUNNER_STRESS=1` for the two largest sizes. The synthetic fixture calls the authenticated Plug routes with an in-memory Store. It times submission through terminal polling, including concurrent zero-filled stdout and stderr, one oversized stdout record for nonempty runs and a short Pi turn. This measures transport rather than realistic model traffic.

| Bytes per stream | Trials | One credit, split writes | Eight credits, combined writes |
| --- | ---: | ---: | ---: |
| No bulk bytes | 21 | 22 ms | 24 ms |
| 8 MiB | 5 | 60 ms | 42 ms |
| 64 MiB | 3 | 282 ms | 174 ms |
| 100 MiB | 1 | 515 ms | 246 ms |
| 10 GiB | 1 | 39.83 s | 23.32 s |

Local medians on macOS arm64, OTP 28, two schedulers, measured in separate runs. At 10 GiB per stream the optimized reader drained 878 MiB/s combined. Peak sampled VM binary allocations were 4.92 MiB. This excludes native process memory and can miss peaks.

In a separate tuning trial at 128 MiB per stream, combined writes with 1, 2, 4, 8, 16 and 32 credits took 486, 384, 336, 307, 306 and 307 ms respectively (three-run medians). Eight credits reached the plateau without the additional buffering of larger windows. Split writes took 510 ms with one credit and 319 ms with eight.

### Earlier measurements

A synthetic single-reader trial replayed 16 KiB JSONL deltas in separate VMs with two schedulers.
Sampling every 2 MiB gave peak sampled VM totals of 56,506,892 bytes for 100 MiB and 56,413,780 bytes for 10 GiB.
These results cover only the reducer.

Before the switch to short reads, a separate synthetic server trial suspended the Store during one command in each two-scheduler VM. The command wrote one oversized record and exited 7. After resuming the Store, both attempts showed exit 7 and one discarded record. Samples about 10 ms apart gave these peaks:

| Stream | VM bytes | Binary bytes | Largest sampled mailbox | Worker time | Throughput |
|---|---:|---:|---:|---:|---:|
| 100 MiB | 62,513,054 | 437,600 | 1 | 176 ms | 568 MiB/s |
| 10 GiB | 62,549,086 | 502,576 | 1 | 12,342 ms | 830 MiB/s |

This tests pipe draining under delayed storage, not sustained JSON decoding or disk failure. Samples can miss peaks. No production memory or latency budget has been agreed.

## Target requirements and remaining checks

1. Read harness events locally. For Pi, use `pi -p --mode json`. Keep stderr separate.
   Use the same reviewed prompt, task, model and permissions as the [manual trial](manual-trial.md).
   Treat the session header as metadata. Count usage once per completed assistant message. Exclude deltas and repeated turn summaries.
   Record attempt ID, harness, provider, model, selected settings, prompt digest, timing, tool counts and error categories.
   Separate input, output, cache reads and cache writes. Record reported cost and currency only when known. Use null for missing values.
   Keep stream completeness, child exit and human assessment independent. Apply the project retention policy to the answer.
   Send only allowlisted metrics to Honeycomb. Exclude task text, reasoning, credentials, arguments, paths, tool payloads and answer text.
   Raw streams can contain private content. Discard each raw record after processing.
2. Bound runtime memory independently of stream length. Start with 16 KiB reads and a 1 MiB record limit before decoding.
   Read on demand from a local pipe. Split bytes on LF, remove optional CR and decode only complete JSON objects.
   Enforce the limit across chunks. Discard oversized records through the next LF without retaining their remaining bytes.
   Keep full streams out of memory. Avoid `System.cmd/3`, unbounded line reads, event lists and per-event queues.
   Extract bounded scalar fields immediately. Copy retained strings out of large binaries. Keep fixed counters per active attempt.
   Limit simultaneous readers. Use synchronous writes or bounded batches with backpressure. Bound write time and retry counts.
   On storage failure, keep draining stdout, flag incomplete metrics and preserve the child exit status. Never rerun the command.
3. Prove the bounds before enabling collection. Use synthetic JSONL, a slow sink and an isolated VM.
   Record peak VM memory, binary memory, reader and writer mailbox lengths, throughput and discarded records.
   Set the concurrency cap and memory budget before testing. Reject growth proportional to total bytes or elapsed time.

## Input identity

The [manifest](prompts.md#replay-a-composition) identifies the public composition. The `markdown-v1` renderer joins files with one LF.
It appends the policy for a selected profile. Assign a new renderer ID to each change in byte format.
`show` reports `model_input: "unknown"`. The harness controls the final request.

The following proposal adds private fingerprints:

- Record public prompt paths in order, for example `base/8843e07b0273-ponytail.md`. Verify each against its full SHA-256 in the pinned catalog.
- Include each effective `AGENTS.md` in load order, including nested instructions. Hash the bytes when the harness loads them.
  Record whether context loading was disabled, observed or unknown. Never infer inclusion from a file's presence.
- Keep the existing composition digest for pinning. Separately fingerprint exact stdin bytes, including task delimiters, newlines and task text.
  Use project-keyed HMAC-SHA-256 for private inputs, including project instructions, task text and combined private payloads. Keep keys local.
- If the harness exposes the final model request, fingerprint each request at dispatch, including system instructions, messages and tool definitions.
  Associate each fingerprint with its turn and retry. Record the harness version and model. Exclude credentials and transport headers.
  Otherwise mark model input unknown.
- Store only fingerprints by default. Keep approved artifacts separately under the [MVP retention rules](mvp-spec.md#r3-keep-local-evidence-for-verification-and-gepa).

Check that reordering prompts changes the composition digest but preserves individual hashes. Change only the task and check only downstream fingerprints change.
Change a loaded instruction and check its fingerprint changes. Disable discovery and confirm no automatic instruction appears in the manifest.

See [GEPA traceability](gepa.md) for local content resolution, evaluation and feedback. A fingerprint alone cannot recover prompt text.

## Acceptance checks

| Scenario | Required result |
|---|---|
| Framing | Split UTF-8 and CRLF across reads. Parse multiple records per chunk. Preserve Unicode separators inside strings. |
| Accounting | Replay two turns with deltas, tool calls and repeated summaries. Match exact totals. Leave absent cost unknown. |
| Invalid input | Feed malformed JSON, unknown events and a partial final record. Ignore unrelated event types. Count malformed records and flag data loss without logging payloads. |
| Oversize | Send 100 MiB without LF, then LF and a valid record. Retain at most the configured record buffer and resume parsing. |
| Sustained load | Compare 100 MiB and 10 GiB streams at the concurrency cap. Throttle writes. Confirm bounded memory and queues. |
| Failure and privacy | Disconnect storage and exit nonzero. Preserve status, warn once and check logs, SQLite and HTML for synthetic secrets. |
