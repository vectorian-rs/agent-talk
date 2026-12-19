# 2. Run registered commands on the server

Implement only this change in Agent Talk. Follow the [session rules](../implementation-plan.md#session-rules) and [R1](../mvp-spec.md#r1-submit-and-control-one-attempt).
Require step 1 authentication and project profiles on main. Inspect the CLI, HTTP routes, store, runner and supervision tree.

## Result

The CLI submits work and exits after HTTP 202. A [task category](../design.md#task-categories) or prompt path does not choose a command, schedule the next task or authorize a deployment. The server owns the process and records its result independently.

## Change

- Implement the [proposed interface](../mvp-spec.md#proposed-interface) for submission and lookup. Remove client execution, arbitrary command arguments and public completion.
  Keep the CLI limited to [project discovery](../mvp-spec.md#project-discovery), API requests, stdin and response formatting. Remove its process monitor and reader dependencies.
- Resolve the project and execution profile on the server. Validate the pin and bound task bytes before admission.
  Atomically persist the request ID, private request fingerprint, attempt ID, manifest and initial state before launch.
- Implement the [planned-task API](../mvp-spec.md#planned-task-api) and [RunTask contract](../tasks.md#runtask-contract). Use the [versioned task resolver](../tasks.md#preview-one-task-now) for v1. Keep `AgentTalk.Plan.preview!/4` for legacy local previews.
  Validate the reviewed set at activation, check context files against the pinned tree and resolve exact harness, model and tool requests against server policy. Recheck the [execution inputs](../mvp-spec.md#requests) at admission.
  Store the active plan and progress in SQLite only. Serve `status` through the authenticated API. Test recovery after restart without a state file and isolation across plan revisions.
  Test explicit B1 → B2 handoff, stale bindings, missing authority and target changes with an unchanged prompt pin. Never dispatch another task.
- Return the original ID for an identical request, even while busy. Reject changed content under that ID.
  Admit one active attempt. Reject unrelated excess work. Never relaunch after a lost response or restart.
- Start a temporary supervised worker independent of the HTTP caller. Use the registered directory, executable, arguments and permitted environment.
  Support plain tracking without Pi. Deliver pinned prompt and task bytes through stdin for composed runs.
- Record launch failure or exit once. Expose state and exit by ID. Keep payloads out of SQLite by default.
  Refuse unsupported profiles until their stream and cleanup requirements pass. Never fall back to local execution.

## Verify

Block a synthetic child until the submitting CLI exits. Check one launch in the registered directory and retrieve exit 7 separately.
Exercise `status`, `preview` and `run-task` without project or plan arguments from the root and a subdirectory. Reject missing or invalid root files, copied IDs in another checkout and attempts to inherit a parent repository's configuration. Verify no launch or attempt on refusal.
Race duplicate and conflicting requests. Disconnect after admission. Check capacity, stale pins, exact stdin and refusal of client completion.
Replace obsolete CLI launch tests with equivalent server tests. Measure submission latency separately from child execution.
Complete R1.S2 and R1.S3. Record partial R1.S1 and R2.S1 coverage. Leave full Pi lifecycle and output retrieval to steps 3 and 5.
