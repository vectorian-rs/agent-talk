# 4. Export OpenTelemetry to Honeycomb

Implement only this change in Agent Talk. Follow the [session rules](../implementation-plan.md#session-rules) and [telemetry contract](../mvp-spec.md#honeycomb-via-opentelemetry).
Require step 3 server stream accounting on main. Inspect the attempt lifecycle, Pi events, store and Mix dependencies.

## Result

One attempt has one trace. SQLite links to its trace ID. Execution and retrieval work without Honeycomb.

## Change

- Configure server-side OpenTelemetry and a bounded OTLP exporter. Document optional Honeycomb setup without real keys.
  Keep export credentials outside Git, child environments, logs and spans. Use a local test endpoint only.
- Carry the attempt trace across worker processes. Record terminal state, exit, duration, completeness and safe error categories.
  Link later assessment events by attempt ID. Keep assessment independent of process status.
- Map observed agent, inference and tool operations to the specified GenAI fields. Use aggregate usage when request boundaries remain unknown.
  Keep missing counts and costs unknown. Avoid duplicate usage. Keep attempt IDs off metric dimensions.
- Build telemetry from an explicit allowlist. Exclude task text, answers, prompts, diffs, arguments, paths, raw errors, credentials and feedback.
  Bound queues, timeouts and retries. Never block pipe draining, change the child outcome or rerun a task on export failure.

## Verify

Capture actual OTLP traffic locally. Check trace linkage, operation timing, token and cache counts, failure status and assessment events.
Inject private markers into every stream, input, tool payload and error. Check decoded exports, resource attributes, logs and HTML.
Disconnect and throttle the collector. Verify bounded queues, unchanged SQLite results, normal retrieval and one child launch.
Complete the export checks for R2.S2. Record any remaining load or privacy gaps. Never contact Honeycomb during tests.
