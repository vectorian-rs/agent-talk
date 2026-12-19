# P1. Browse registered projects, active plans and blockers

**Local development.** Select an enabled project and explain its requirements, decisions, dependencies and verified progress without a login or CLI.

## Read a project

- Serve `/projects` and `/projects/:id`. List only authorized registrations, including those with no active plan. Never enumerate repositories on disk.
- Reuse the [status projection](../../lib/agent_talk/store.ex) and [pinned checkout checks](../../lib/agent_talk/checkout.ex). Match the active revision before combining Git definitions with progress. Do not silently use HEAD or build an execution snapshot for browsing.
- Show the approved specification as escaped text, relevant planning decisions, ordered task IDs, dependencies, attempt state and verified progress. Explain missing prerequisites. A verified dependency passes references, not source edits. Do not infer approval or readiness from exit 0.

## Ownership

Own project pages, project tests and shared navigation, layout, CSS and access checks. Default to no shared registrations. Keep review-only sessions unchanged. No writes, draft controls, execution grants or speculative routes for other features.

## Acceptance

1. Register two synthetic projects. One has no active plan. In the other, show why a dependent task is blocked after an unassessed exit 0. Verify the prerequisite independently and refresh. Replace the active revision and show no inherited progress.
2. Test no enabled registrations, stale definitions, markup in approved text, wrong project, disabled access and a review-only cookie. Never expose private fields, change progress or create an attempt.
3. Exercise real loopback navigation, keyboard, back/forward and a narrow screen with scripts disabled. Hand off the authorized project lookup and layout to P2 and P3.

## Permission decision

The owner chose [local browsing](../hub.md#browse-projects-locally) instead of a project login for P1. Only explicitly enabled registrations are visible. All local users can read those projects. There is no project cookie, sign-in code or expiry. Disable the setting and restart to revoke access. A Review session has no effect on visibility. This exception does not apply to P2 or P3.

## Integration

- Route through `AgentTalk.Web`. For separate signed-in features use `Browser.call(conn, cookie, page, submit)`. The callbacks receive the connection, session key and request path; submit also receives the parsed form. Check `Browser.csrf(session, path)` and the exact fields on each signed-in POST. Keep feature-specific body limits and action checks.
- `Browser.authorized_project(config, :project_read, id)` returns `{:ok, registration}` or `:not_found`. All other actions fail closed. Add separate checks for authenticated actions after owner review. Pass the server registration to the feature handler, never the template. P2 draft authoring and P3 preview, attempt read, submission and cancellation must not reuse read permission.
- Wrap compiled, escaped EEx content with `View.project_page(body)`. Use the existing header, focus styles, `.heading` and `.projects` list. Do not expose raw registration or task maps. For P3 use only the active revision; P2 must support no active plan.

Follow the [parallel development plan](https://github.com/vectorian-rs/agent-talk/blob/df3f8c42112ce9bebe4e75be34d708fbe41202b1/docs/implementation-plan.md#parallel-development) in [#53](https://github.com/vectorian-rs/agent-talk/pull/53). Coordinate shared files only through main. Check [R4](../mvp-spec.md#r4-inspect-work-and-review-results) before changing any access. Run [baseline checks](../mvp-verification.md#baseline-checks) and test through the real browser and CLI before merge. No live trials or deployment.
