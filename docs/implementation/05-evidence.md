# 5. Retain local evidence for GEPA

Implement only this change in Agent Talk. Follow the [session rules](../implementation-plan.md#session-rules) and [R3](../mvp-spec.md#r3-keep-local-evidence-for-verification-and-gepa).
Require steps 1–4 on main. Read [input identity](../instrumentation.md#input-identity), [prompt replay](../prompts.md#replay-a-composition) and [GEPA](../gepa.md).

## Result

An authorized operator can recover a scored example offline from one attempt ID. Unapproved private content stays unavailable.

## Change

- Link manifests, revision, effective instruction fingerprints, stdin identity, settings, turns, tool calls and assessments in SQLite.
  Use project-keyed HMAC-SHA-256 for private fingerprints. Mark unobserved model input unknown.
- Default to metadata only. Require explicit project approval, size limits and expiry for each retained artifact type.
  Store approved task input, output, diffs and verification evidence locally. Restrict large files and delete expired content.
  Authenticate retrieval through `show`. Report missing, expired or unapproved output without exposing private paths.
- For structured task profiles, validate the [agent report](../contracts.md#4-result) separately from process exit and assessment. Treat missing or malformed reports as incomplete.
- Allow one assessment after completion. Store case ID, split, fixture revision, expected result, rubric, evaluator, score and actionable feedback.
  Score required checks passing as 1 and demonstrated failure as 0. Keep infrastructure failures and missing evidence unscored.
- Reconstruct candidates from verified immutable files. Produce an offline training example with inputs, generated output, score and feedback.
  Exclude validation, test and incomplete cases from reflection. Never export private data or invoke an optimizer.
- Show active attempts, newest 100, group totals, assessment coverage and duration. Keep private artifacts outside HTML and telemetry.

## Verify

Finish R1.S1 with a blocked Pi fixture and a second CLI. Test two projects, restart, exact replay and altered files.
Race assessments. Test approved, denied and expired artifacts. Verify passing, failing and incomplete cases with Honeycomb offline.
Check R3.S1 and R3.S2. Recheck all [seven scenarios](../mvp-spec.md#acceptance-scenarios). Report outstanding gates without declaring release readiness.
Defer automated GEPA, Parquet, LiveView and any live provider trial.
