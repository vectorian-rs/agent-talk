# 5a.2. Export reported usage and cost without replay

An operator comparing two AUTH-1 attempts needs to distinguish a reported zero from an unknown cost. A lost collector reply must not cause the hub to report the same cost again.

Follow the [session rules](../implementation-plan.md#session-rules) after [reliable submission](05a1-submission.md). Preserve the [telemetry allowlist](../mvp-spec.md#honeycomb-via-opentelemetry). SQLite remains authoritative. Optional traces can be missing. Do not promise exactly-once delivery by a collector.

## Reproduce the two faults

- Accept one POST on a loopback HTTP/1.1 listener. Read the next body completely, then close the connection without replying. With OTP 28.4.1, two exporter calls produced three POSTs. The second body arrived twice despite `autoretry: 0`. Count raw requests before any collector deduplication.
- Send Pi usage through the real reader and exporter. The reported cost `0` produced an OTLP `intValue` while `0.125` produced a `doubleValue`.

## Change and verify

1. Prevent the HTTP client from replaying POSTs. Try a fresh connection per export first. Repeat the lost-reply case and test a redirect and a 503 with `Retry-After`. Require at most one POST per export, no redirect and no retry. A later assessment is a distinct export on the original trace.
2. Export each known cost once on the agent span as `agent_talk.cost` with `doubleValue` and USD. Test zero, whole and fractional amounts. Omit both cost and currency when unknown. Keep token counts integral. Check missing usage, cache totals and signed integer limits in decoded traffic.
3. Hold both exporter slots with explicit test signals rather than sleeps. Submit another attempt. Require no backlog, no extra launch and normal retrieval when the export drops. Release the slots and verify a later export succeeds. Retain the connection and request deadlines.
4. Check the original SQLite result, trace linkage, independent assessment and private markers with export disabled, disconnected and saturated. Keep payloads and raw errors out of traces, logs and HTML.

Update the [trace guide](../instrumentation.md#trace-an-attempt) and [local trace checks](../mvp-verification.md#local-trace-checks) with measured R2.S2 results. Test only on loopback. Do not contact Honeycomb.
