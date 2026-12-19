# P2. Draft a specification and a detailed execution plan

**Browser route integrated; production authoring denied pending owner review.** Turn a request into an editable specification and ordered tasks ready for owner review in Git, even without an active plan.

## Prepare a draft

- At `/projects/:id/plan`, start from a request, a registered project and a pinned source revision. Support manual refinement of observable MUST/WHEN/THEN scenarios, including refusals. Keep unresolved decisions visible.
- Capture repository findings, decisions, context, constraints, dependencies, expected inputs and output, simplification, retesting and independent domain checks in [existing task fields](../tasks.md#read-a-task-file). Show which tasks cover each scenario. Require human review of coverage; structural validation cannot prove it.
- Validate the ordered set with [TaskDefinition](../../lib/agent_talk/task_definition.ex). Offer the proposed Markdown and one v1 JSON file per task for explicit export. Show the ordered IDs for owner registration. No second task schema or plan file. Never write into the registered checkout, commit, activate, approve or execute.

## Ownership

Own the planning handler, its EEx templates and planning tests. Use bounded forms and escaped text. Authoring is distinct from reading a project. No provider, background agent or stored private drafts by default. Work from synthetic inputs until the owner reviews authoring access.

## Acceptance

1. Start without a plan. Refine one requirement, add a refusal and a dependency, and inspect both checks. Show unresolved inputs rather than guessing. Preserve edits on validation errors.
2. Reject invalid IDs, dependency order, missing context, oversized data and stale source. Prove a read-only session cannot author or export. No changes to the registered Git tree, active plan or attempts.
3. Transfer the exported definitions to a disposable Git fixture. In a separate owner step, register, activate and preview them through the real CLI. Verify the intended order, inputs and checks. No execution.

## Using the draft editor

An authorized author on a shared project can select **Projects → project → Create specification and plan** or open `/projects/:id/plan` directly. The [handler](../../lib/agent_talk/planning.ex) renders a form, not a saved draft. Start with a feature request, then add scenarios and tasks as needed. Use **MUST NOT** for refusals (start the MUST field with NOT). Give each scenario a stable ID. Reference those IDs in each task. Choose an activity from the prompt field suggestions or copy its exact [catalog path](../tasks.md#read-a-task-file) from the expandable list. Append optional paths separated by spaces. The activity comes first even if preview renders the base first. Move a task up to change its position; dependencies must refer to earlier tasks. **Check draft** shows coverage and ordered IDs. Resolve open questions before export. Nothing is generated or run.

For each dependency, identify the expected references in **Required inputs and formats**. A verified result transfers references, not source edits. If B needs code from A, record the gap in open questions. Integrate reviewed changes in Git first. Plan remaining work at the new commit and check paths, dependencies and inputs again. Progress does not transfer.

The pin is the registered checkout’s committed HEAD, not uncommitted changes or the active plan. The handler checks the project identity at that commit. If HEAD moves, review the new revision and explicitly update the pin. Check context again. Validation checks paths against Git, not the working directory. It cannot prove the findings, completeness of coverage, availability of external inputs or suitability of the checks.

The form accepts up to 24 scenarios and 24 tasks, 4096 bytes per field and 128 KiB for the decoded draft measured as JSON. It redisplays edits on validation errors and stale pins. Malformed forms and drafts over the row or total limit are rejected without redisplay. The server stores no draft. Keep secrets out of all fields.

**Export** validates again and downloads a ZIP made in memory. It contains only:

- `.agent-talk/specs/<spec>.md` — request, project, source pin, findings, decisions, behavior, checks and scenario coverage.
- `.agent-talk/tasks/<id>.json` — one [v1 definition](../tasks.md#read-a-task-file) per task. Covered scenarios become acceptance entries. Inputs, output, decisions, simplification and retesting use constraints. Context holds paths; check holds independent domain criteria.

Each file must fit in 64 KiB. Inspect the files separately before copying them into a clean review checkout. Review the diff, order and requested capabilities. The owner selects the **new reviewed commit**, specification ID and ordered task IDs in [private configuration](../hub.md#activate-a-reviewed-plan). The source pin in the specification describes the starting point. Export does not grant registration or execution authority.

## Access and integration contract

[Web](../../lib/agent_talk/web.ex) routes the exact planning path to the [draft boundary](../../lib/agent_talk/planning/browser.ex). Production configuration supplies no grant lookup or sign-in mechanism. Local browsing and Review cannot authorize planning. The project detail link requires both P1 visibility and a current author grant. Direct access requires registration and the grant, not an active plan. Unknown projects and missing grants both return 404.

Only isolated tests inject a server function `draft_expiry(session, {project_id, :draft_author})`. It returns an absolute monotonic expiry in seconds or nil on denial or revocation. The boundary rechecks registration and the exact pair on every request, after reading the POST body. It accepts only 1–900 seconds remaining. The opaque project cookie is separate from Review. P3 must not use draft authority for any action. No shared grant store or grant issuance policy is defined here.

GET requires no Origin. POST requires the exact loopback origin, URL-encoded body (512 KiB maximum), unique canonical fields and a session- and path-bound CSRF token. No query parameters. The page uses same-origin referrers so native form POSTs send the origin. Review retains its three-field decoder. Only HTML goes through the shared project layout.

## Verification boundary

[Planning tests](../../test/planning_test.exs) exercise the loopback route, including grant removal between requests, stale commits and deterministic ZIP download. A separate owner fixture transfers the export to a disposable clone, commits it and registers the reviewed revision. CLI activation and preview check the first task. Local preview checks the dependent task; hub preview refuses it without verified prerequisite evidence. No tasks run.

See [PR #55](https://github.com/vectorian-rs/agent-talk/pull/55) for browser evidence. The owner must decide who may issue and revoke a short-lived draft grant for an individual registered project before production access can be implemented.
