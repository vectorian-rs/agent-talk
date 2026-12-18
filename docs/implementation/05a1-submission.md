# 5a.1. Recover a submission without launching twice

An operator submits AUTH-1 with request ID `account-1`. The connection closes before the CLI prints an attempt ID. Did the server start work?

Follow the [session rules](../implementation-plan.md#session-rules) after the [dashboard](05a-dashboard.md). Preserve [R1](../mvp-spec.md#r1-submit-and-control-one-attempt). Admission means the server has committed the attempt to SQLite. Preparation alone is not admission.

## Operator contract

| Result | Operator action |
|---|---|
| HTTP 202 and an attempt ID | Use `show` with that ID. The command may still be running. |
| Definite refusal | Explain the invalid request or conflict. This submission started no new work. |
| Timeout, lost reply or invalid acceptance response | Report **acceptance unknown** and the request ID on stderr. Do not generate a new ID. |

To continue after an uncertain result, explicitly submit the identical request with `account-1`. This can start work if the server never admitted it. If admitted, return the original attempt ID even after completion or restart. Never retry automatically.

## Change

- Reproduce the current failure: a 5.2-second resolver outlived the Store caller's five-second timeout and the command still ran. Increasing the timeout alone leaves all other Store calls waiting.
- Check for an existing request before expensive work. Resolve Git inputs and compose prompts outside the serialized Store. Bound preparation time and concurrency. Reject excess work rather than queueing it. Release preparation capacity on failure or caller loss.
- At admission, check the request ID and fingerprint again. Reject changed content under an existing ID. Confirm the plan revision, selected inputs, both pins, owner approval and execution capacity still match. Reject expired or stale preparation, including results from a previous server instance.
- Commit once before launch. Keep accepted work independent of the client. Never free execution capacity before process-group cleanup. Preserve the existing CLI and API; document recovery for `track`, `run` and `run-task`.

## Verify through the CLI and HTTP

1. Hold preparation at a test barrier. Read status, retrieve a prior attempt and refresh the dashboard before releasing it. Check cancellation of an active attempt remains responsive under competing submissions.
2. Race identical and changed requests. Count SQLite attempts and actual child launches. Require one original ID, one launch and no second launch after a lost response or restart.
3. Expire preparation, replace the plan or restart with changed approval before admission. Release the stale result. Require no attempt or launch from it. Check a fresh request can proceed.
4. Drop the HTTP reply before and after commit. Check the CLI reports uncertainty without private inputs. Report preparation and acceptance latency separately from execution for R1.S2 and R1.S3.
