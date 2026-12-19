# P1. Browse registered projects, active plans and blockers

**Local development.** Select a registered project and explain its requirements, decisions, dependencies and verified progress without a login or CLI.

## Read a project

- Serve `/projects` and `/projects/:id`. List all registrations, including those with no active plan. Never enumerate repositories on disk.
- Reuse the [status projection](../../lib/agent_talk/store.ex) and [pinned checkout checks](../../lib/agent_talk/checkout.ex). Match the active revision before combining Git definitions with progress. Do not silently use HEAD or build an execution snapshot for browsing.
- Show the approved specification as escaped text, relevant planning decisions, ordered task IDs, dependencies, attempt state and verified progress. Explain missing prerequisites. A verified dependency passes references, not source edits. Do not infer approval or readiness from exit 0.

## Ownership

Own project pages, project tests and shared navigation, layout, CSS and request checks. Browsing does not modify state.

## Acceptance

1. Register two synthetic projects. One has no active plan. In the other, show why a dependent task is blocked after an unassessed exit 0. Verify the prerequisite independently and refresh. Replace the active revision and show no inherited progress.
2. Test no registrations, stale definitions, markup in approved text, and unknown projects. Never expose private fields, change progress or create an attempt.
3. Exercise real loopback navigation, keyboard, back/forward and a narrow screen with scripts disabled. Hand off the registration lookup and layout to P2 and P3.

See the [single-operator design](../design.md#one-operator-one-laptop). All registered projects appear without a login.

## Integration

- Route through `AgentTalk.Web`. Resolve the registration on the server and pass it to the handler, never the template. Do not add a project login or permission checks for the operator.
- Keep host, origin and form checks. Validate the selected project, action and inputs on every request.
- Wrap compiled, escaped EEx content with `View.project_page(body)`. Use the existing header, focus styles, `.heading` and `.projects` list. Do not expose raw registration or task maps. For P3 use only the active revision; P2 must support no active plan.

Follow the [parallel development plan](https://github.com/vectorian-rs/agent-talk/blob/df3f8c42112ce9bebe4e75be34d708fbe41202b1/docs/implementation-plan.md#parallel-development) in [#53](https://github.com/vectorian-rs/agent-talk/pull/53). Coordinate shared files only through main. Check [R4](../mvp-spec.md#r4-inspect-work-and-review-results) before changing any access. Run [baseline checks](../mvp-verification.md#baseline-checks) and test through the real browser and CLI before merge. No live trials or deployment.
