# JSONL instrumentation plan

Decision: require JSONL stdout for agent event metrics. Keep plain command tracking independent of event collection.
Today, `track` and `run` record attempt metadata only. Neither command parses stdout. The streaming reader is not implemented.

## Requirements

1. Read harness events locally. For Pi, use `pi -p --mode json` instead of `--mode text`. Keep stderr separate.
   Use the same reviewed prompt, task, model and permissions as the [manual trial](manual-trial.md).
   Treat the session header as metadata. Count usage once per completed assistant message, never from deltas or repeated turn summaries.
   Record attempt ID, harness, provider, model, selected settings, prompt digest, timing, tool counts and error categories.
   Separate input, output, cache reads and cache writes. Record reported cost and currency only when known. Missing values are not zero.
   Keep stream completeness, child exit and human assessment independent. Deliver final answer text to the local caller, not the hub.
   Send only allowlisted metrics. Exclude task text, reasoning, credentials, arguments, paths, tool payloads and answer text.
   Do not archive raw JSONL in this iteration. Raw streams can contain private content. Do not pipe them to the shared dashboard.
2. Bound Elixir memory independently of stream length. Start with 16 KiB reads and a 1 MiB record limit before decoding.
   Read on demand from a local pipe. Split bytes on LF, remove optional CR and decode only complete JSON objects.
   Enforce the limit across chunks. Discard oversized records through the next LF without retaining their remaining bytes.
   Never collect stdout with `System.cmd/3`, unbounded line reads or a list of events. Do not queue one message per event.
   Extract bounded scalar fields immediately. Copy retained strings out of large binaries. Keep fixed counters per active attempt.
   Limit simultaneous readers. Use synchronous writes or bounded batches with backpressure. Bound write time and retry counts.
   On storage failure, keep draining stdout, flag incomplete metrics and preserve the child exit status. Never rerun the command.
3. Prove the bounds before enabling collection. Use synthetic JSONL, a slow sink and an isolated Elixir VM.
   Record peak VM memory, binary memory, reader and writer mailbox lengths, throughput and discarded records.
   Set the concurrency cap and memory budget before testing. Reject growth proportional to total bytes or elapsed time.

## Input identity

Record an ordered input manifest per attempt. Distinguish what Agent Talk supplied from what the harness sent to the model.

- Record the position, role, opaque source ID and full SHA-256 of each selected public Markdown prompt. Never use filename prefixes as evidence.
- Include each effective `AGENTS.md` in load order, including nested instructions. Hash the bytes at load time, not files read after execution.
  Record whether context loading was disabled, observed or unknown. Never infer inclusion from a file's presence.
- Keep the existing composition digest for pinning. Separately fingerprint exact stdin bytes, including task delimiters, newlines and task text.
  Use project-keyed HMAC-SHA-256 for private inputs, including project instructions, task text and combined private payloads. Keep keys local.
- If the harness exposes the final model request, fingerprint each request at dispatch, including system instructions, messages and tool definitions.
  Associate each fingerprint with its turn and retry. Record the harness version and model. Exclude credentials and transport headers.
  Otherwise mark model input unknown. JSONL events and stdin alone do not prove which instructions reached the model.
- Store identifiers and fingerprints only. Stream hashes without retaining payloads. A matching fingerprint verifies candidate bytes, not their meaning.

Check that reordering prompts changes the composition digest but preserves individual hashes. Change only the task and check only downstream fingerprints change.
Change a loaded instruction and check its fingerprint changes. Disable discovery and confirm no automatic instruction appears in the manifest.

See [GEPA traceability](gepa.md) for local content resolution, evaluation and feedback. A fingerprint alone cannot recover prompt text.

## Acceptance checks

| Scenario | Required result |
|---|---|
| Framing | Split UTF-8 and CRLF across reads. Parse multiple records per chunk. Preserve Unicode separators inside strings. |
| Accounting | Replay two turns with deltas, tool calls and repeated summaries. Match exact totals. Leave absent cost unknown. |
| Invalid input | Feed malformed JSON, unknown events and a partial final record. Count skips and flag lost data without logging payloads. |
| Oversize | Send 100 MiB without LF, then LF and a valid record. Retain at most the configured record buffer and resume parsing. |
| Sustained load | Compare 100 MiB and 10 GiB streams at the concurrency cap. Throttle writes. Confirm bounded memory and queues. |
| Failure and privacy | Disconnect storage and exit nonzero. Preserve status, warn once and check logs, SQLite and HTML for synthetic secrets. |
