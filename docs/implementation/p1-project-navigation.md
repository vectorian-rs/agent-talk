# P1. Browse registered projects, active plans and blockers

**Proposed result:** Select a project and explain its requirements, decisions, dependencies and verified progress without using the CLI after sign-in.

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

## Integration

Follow the [parallel development plan](https://github.com/vectorian-rs/agent-talk/blob/68238e69c3df77a1a22d4d001cc7448f90910fe0/docs/implementation-plan.md#parallel-development) in [#53](https://github.com/vectorian-rs/agent-talk/pull/53). Coordinate shared files only through main. Check [R4](../mvp-spec.md#r4-inspect-work-and-review-results) before changing any access. Run [baseline checks](../mvp-verification.md#baseline-checks) and test through the real browser and CLI before merge. No live trials or deployment.
