# JSONL instrumentation

## Which changes improve delivery?

We want to compare the cost and time of meeting the same requirements across vendors, versions and dates. A faster model can cost more if it needs extra reviews. A new harness can reduce tool failures without changing the model. A planning prompt can prevent a defect that would otherwise appear after deployment.

To tell these effects apart, link the task and checks to the exact configuration, each attempt and the independent assessment. Change one component at a time when possible. Keep prices separate from usage. A price cut can reduce spend without changing how much work the agent does.

See the [comparison design](research/agent-workflows.md#a-comparison-agent-talk-should-support) for repeated trials, unknown model versions and approval criteria. These are goals. The reader below measures one command, not the full project or human review time.

## Would a new tool save work?

The current Pi summary can tell us that a task took 20 tool calls. It cannot tell us whether the agent repeated the same search. We propose recording the order, approved tool name, duration and outcome of each observed call. Record the tool versions offered to the agent separately from the tools it used. Mark gaps as unknown. Do not retain arguments, file paths or results in these events.

Suppose many attempts contain `search → read → search → read`. That pattern suggests a question, not a diagnosis. Reproduce the task on a test repository. Check whether the agent is looking for a definition and its callers. Compare two changes separately:

- Replace the search command with a faster one. Does the same sequence finish sooner?
- Offer one lookup that returns the definition and callers. Does the agent need fewer calls and less context?

Count failures, returned bytes where available, model usage, time to verification and reviewer effort. Include the cost of maintaining a custom tool. Reject a change that hides errors, broadens access or weakens a check. See [what to test beyond prompts](research/agent-workflows.md#what-to-test-beyond-prompts).

## What the hub records today

The hub discards plain output and stderr at the source. For [Pi profiles](hub.md#observe-a-pi-session), the worker reads stdout through a private FIFO in 16 KiB chunks. The pipe slows the writer when the reader falls behind. Records over 1 MiB are discarded through the next newline. The hub stores only the summary, not the answer.

Use `agent-talk show ATTEMPT` to inspect the manifest, summary, process exit and assessment separately.
A composed attempt records the configuration filename, full SHA-256, renderer ID, ordered prompt paths and composition digest.
It also records the stage, profile and tool list.
Plain tracking has no prompt manifest beyond its stage and digest marker. Older attempts without details have no replay evidence.
The reader sums main assistant usage at message end. It ignores tool-internal usage, deltas and repeated turn summaries.
The harness supplies the cost estimate. Missing costs remain null. Use only non-sensitive provider and model identifiers.
The reader counts tool starts and reported failures. The summary includes up to 256 ordered turns and tool calls, with observed start and end times in Unix nanoseconds. These are receipt times, not provider timings. Only configured tool, model and provider names can appear. The version comes from registration. The summary excludes tool arguments and results.
The reader sets `complete` after settlement if the last turn has an assistant completion and no records were discarded. Unmatched operations, excess activity, lost collection or a failed summary write leave it incomplete.
Check task success and token coverage separately.
Use one reader at a time. The hub admits one attempt. The owner controls retries.

The reader keeps one fingerprint of the last assistant message. It ignores identical repeated completions within that turn.
An agent, turn or assistant message start clears the fingerprint and the answer. Earlier usage remains in the totals.
Identical replies in distinct turns count separately. The reader cannot identify replayed turns without stable event IDs.

## Reader measurement

A synthetic single-reader trial replayed 16 KiB JSONL deltas in separate VMs with two schedulers.
Sampling every 2 MiB gave peak sampled VM totals of 56,506,892 bytes for 100 MiB and 56,413,780 bytes for 10 GiB.
These results cover only the reducer.

A separate synthetic server trial suspended the Store during one command in each two-scheduler VM. The command wrote one oversized record and exited 7. After resuming the Store, both attempts showed exit 7 and one discarded record. Samples about 10 ms apart gave these peaks:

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
