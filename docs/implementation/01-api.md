# 1. Authenticate the API and register projects

Implement only this change in Agent Talk. Follow the [session rules](../implementation-plan.md#session-rules) and [R1](../mvp-spec.md#r1-submit-and-control-one-attempt).
Start from the merged client baseline. Inspect `application.ex`, `web.ex` and `cli.ex` under `lib/agent_talk/`.

## Result

The API authenticates every operation. The server resolves a project and permitted execution profile from local configuration.

## Change

- Load one owner-only configuration outside Git. Document a synthetic two-project example and credential setup.
- Validate project IDs, canonical directories, absolute executables, fixed arguments, environment allowlists, timeouts and retention defaults.
  Reject unknown keys, duplicate IDs, missing paths and invalid limits. Fail closed before serving requests.
- Register [target stacks and tool guidance](../tasks.md) with each project. Reuse `AgentTalk.Plan.validate_project!/2`.
  Keep guidance separate from permission checks. Test different target settings across projects.
- Authenticate the CLI using a local credential. Keep it out of arguments, child environments, logs and errors.
  Keep loopback, host, origin, request size and shape checks. Expose only summary data on the dashboard.
- Require registered project and profile IDs on starts. Validate composed pins against the exact rendered bytes.
  Keep prompt selection separate from executable permissions. Preserve prompt-free tracking.
- Keep execution on the client for this step. Never transmit local command arguments to the API or expose server execution yet.

## Verify

Use two temporary project roots. Exercise authorized and unauthorized requests through the real CLI and HTTP server.
Refuse missing and wrong credentials, cross-project profiles, stale or absent pins, executable overrides and malformed requests.
Check unchanged SQLite history and an absent launch marker after refusals. Check for credential leaks with a synthetic marker.
Record partial R1.S2 coverage. Leave request deduplication, capacity and server launch to step 2.
