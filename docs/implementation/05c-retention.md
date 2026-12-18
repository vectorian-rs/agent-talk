# 5c. Retain approved local artifacts

Follow the [session rules](../implementation-plan.md#session-rules) for the [authenticated API and CLI](../hub.md#retain-private-results) and [private review](05b-details.md). Read [R3](../mvp-spec.md#r3-keep-local-evidence-for-verification-and-gepa) and [input identity](../instrumentation.md#input-identity).

## Result

A reviewer can close the CLI, restart the hub and inspect what AUTH-1 changed, what the agent reported and which checks have independent evidence. The working checkout remains unchanged. A missing result is not an empty result.

## Capture and retrieve

- Link manifests, revision, effective instruction fingerprints, stdin identity, settings, turns and tool calls in SQLite. Use project-keyed HMAC-SHA-256 for private fingerprints. Mark unobserved model input unknown.
- Default to metadata only. Require explicit project approval, size limits and expiry per artifact type. Store the [five approved artifact kinds](../contracts.md#artifacts) locally: task, exact stdin, answer or command output, named changes and independent evidence. Keep large artifacts in owner-only local files. Delete expired content.
- Capture approved changes before the temporary snapshot is deleted. Test added, edited and deleted regular files. Reject path escapes and symlinks. Do not retain the entire tree or apply changes to the checkout.
- Keep capture bounded, including temporary files and pending writes. On collection failure, keep draining, preserve the exit and mark evidence incomplete. Never retain raw events, stderr, credentials or private reasoning.
- Link each artifact to its project, attempt, type, content identity, size and expiry. Through authenticated `show`, distinguish available, not retained, incomplete, missing and expired. Recheck access, expiry and content identity on retrieval. Return no private paths. Keep artifacts out of public HTML, logs and telemetry. Never render task bodies or stdin.

## Verify

- Finish R1.S1 with a blocked Pi fixture and a second CLI. Test approved, denied, oversized and expired artifacts across two projects and a restart. Verify deletion and privacy with synthetic markers.
- With a disposable AUTH-1 fixture, compare retrieved bytes with independent expected output and changes. Inject interrupted writes, missing files and a full storage budget. Confirm no partial artifact is served as complete and no failed capture reruns the task.
