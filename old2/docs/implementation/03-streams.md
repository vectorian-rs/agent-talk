# 3. Supervise streams and process lifetime

Implement only this change in Agent Talk. Follow the [session rules](../implementation-plan.md#session-rules) and [R2](../mvp-spec.md#r2-run-and-observe-the-task-on-the-server).
Require step 2 server workers on main. Read [instrumentation](../instrumentation.md), the runner, Pi reducer and store.

## Result

The worker runs Pi in a fresh session, drains both pipes and records one terminal state without restarting the task.

## Change

- Write stdin while draining stdout and stderr separately. Keep raw stderr out of logs. Treat ordinary stdout as bytes.
  Use the existing Pi reader for JSONL stdout. Bound reads to 16 KiB and each record to 1 MiB before decoding.
- Preserve duplicate protection, empty retry semantics and unknown usage. Separate the last answer from the summary.
  Record ordered turn and tool metadata, usage, cost, duration, errors, discarded records and completeness when observable.
- Bound buffers, mailboxes and write waits. Keep draining on parser or storage failure. Flag loss and preserve available exit status.
  Discard private content unless an approved retention policy exists. Never retain raw events or reasoning.
- Implement authenticated cancellation and deadlines. Stop the correct process group, including descendants. Handle launch and exit races.
  Reconcile unfinished records on restart. Never treat a CLI disconnect as cancellation. Never restart a failed task.

## Verify

Use a synthetic Pi executable. Interleave heavy stderr with split Unicode, CRLF, duplicate, malformed, oversized and truncated JSONL records.
Verify exact accounting, an empty final retry, early stdin closure and nonzero exit. Inject reader failure, slow writes and storage loss.
Race cancellation with completion. Test timeout, worker crash and server restart. Verify single completion, no survivors and no relaunch.
Run the [stream and lifecycle checks](../mvp-verification.md#release-gates). Record measurements and unagreed limits separately.
Complete R2.S1. Leave telemetry checks in R2.S2 to step 4 and retained output in R1.S1 to step 5.
