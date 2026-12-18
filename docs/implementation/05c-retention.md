# 5c. Retain approved local artifacts

Follow the [session rules](../implementation-plan.md#session-rules) after 5b. Read [R3](../mvp-spec.md#r3-keep-local-evidence-for-verification-and-gepa) and [input identity](../instrumentation.md#input-identity).

- Link manifests, revision, effective instruction fingerprints, stdin identity, settings, turns and tool calls in SQLite. Use project-keyed HMAC-SHA-256 for private fingerprints. Mark unobserved model input unknown.
- Default to metadata only. Require explicit project approval, size limits and expiry per artifact type. Store approved task input, exact stdin, answer or command output, diffs and verification evidence locally. Restrict large files and delete expired content.
- Authenticate retrieval through `show`. Report missing, expired or unapproved output without exposing private paths. Never retain raw events, stderr, credentials or private reasoning. No artifact contents in HTML or telemetry.
- Finish R1.S1 with a blocked Pi fixture and a second CLI. Test approved, denied, oversized and expired artifacts across two projects and a restart. Verify deletion and privacy with synthetic markers.
