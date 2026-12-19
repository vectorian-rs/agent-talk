# P1. Browse registered projects, active plans and blockers

**Implemented with synthetic grants; production issuance awaits owner review.** Select a project and explain its requirements, decisions, dependencies and verified progress without using the CLI after sign-in.

## Read a project

- Serve `/projects` and `/projects/:id`. List only authorized registrations, including those with no active plan. Never enumerate repositories on disk.
- Reuse the [status projection](../../lib/agent_talk/store.ex) and [pinned checkout checks](../../lib/agent_talk/checkout.ex). Match the active revision before combining Git definitions with progress. Do not silently use HEAD or build an execution snapshot for browsing.
- Show the approved specification as escaped text, relevant planning decisions, ordered task IDs, dependencies, attempt state and verified progress. Explain missing prerequisites. A verified dependency passes references, not source edits. Do not infer approval or readiness from exit 0.

## Ownership

Own project pages, project tests and shared navigation, layout, CSS and access checks. Propose the smallest project-scoped, revocable read grant for owner review before enabling it. Keep review-only sessions unchanged. No writes, draft controls, execution grants or speculative routes for other features.

## Acceptance

1. Register two synthetic projects. One has no active plan. In the other, show why a dependent task is blocked after an unassessed exit 0. Verify the prerequisite independently and refresh. Replace the active revision and show no inherited progress.
2. Test no registrations, stale definitions, markup in approved text, wrong project, expired access and a review-only cookie. Never expose private fields, change progress or create an attempt.
3. Exercise real loopback navigation, keyboard, back/forward and a narrow screen with scripts disabled. Hand off the authorized project lookup and layout to P2 and P3.

## Permission decision

Proposed: a separate authenticated owner operation issues one single-use code for an explicit list of registered project IDs. No wildcard or inherited Review rights. The code lasts two minutes. Exchange it by same-origin POST for one 15-minute read session. A new code, sign-out or hub restart revokes it. The Store holds only the credential digest, scope and expiry. The browser uses a separate HttpOnly, SameSite=Strict cookie scoped to `/projects`. As with Review, use only a trusted loopback host: cookies are not isolated by port.

Only synthetic tests currently call `Store.project_code/1`. There is no API or CLI issuer. Until the owner approves issuance and the visible fields, the public Projects link leads to an access notice. The grant permits listing and reading the approved specification, plan identifiers, task IDs and targets, dependencies, execution states, exit codes, assessments and reference availability. Not permitted: private task text, prompts, reference values, artifacts, paths, policy, other browser scopes or execution changes. Store planning decisions intended for readers in the approved specification.

## Integration

- Route through `AgentTalk.Web` and `Browser.call(conn, cookie, page, submit)`. The callbacks receive the connection, session key and request path; submit also receives the parsed form. Check `Browser.csrf(session, path)` and the exact fields on each signed-in POST. Keep feature-specific body limits and action checks.
- `Browser.authorized_project(config, session, action, id)` returns `{:ok, registration}`, `:unauthorized` or `:not_found`. Only `:project_read` exists. Extend the grant and action check after separate owner review. Pass the server registration to the feature handler, never the template. P2 draft authoring and P3 preview, attempt read, submission and cancellation must not reuse read permission.
- Wrap compiled, escaped EEx content with `View.project_page(body)`. Use the existing header, focus styles, `.heading` and `.projects` list. Do not expose raw registration or task maps. For P3 use only the active revision; P2 must support no active plan.

Follow the [parallel development plan](https://github.com/vectorian-rs/agent-talk/blob/df3f8c42112ce9bebe4e75be34d708fbe41202b1/docs/implementation-plan.md#parallel-development) in [#53](https://github.com/vectorian-rs/agent-talk/pull/53). Coordinate shared files only through main. Check [R4](../mvp-spec.md#r4-inspect-work-and-review-results) before changing any access. Run [baseline checks](../mvp-verification.md#baseline-checks) and test through the real browser and CLI before merge. No live trials or deployment.
