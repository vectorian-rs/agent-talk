# P2. Draft a specification and a detailed execution plan

**Handler implemented; browser route not enabled.** Turn a request into an editable specification and ordered tasks ready for owner review in Git, even without an active plan.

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

The [handler](../../lib/agent_talk/planning.ex) renders a form, not a saved draft. Start with a feature request, then add scenarios and tasks as needed. Use **MUST NOT** for refusals (start the MUST field with NOT). Give each scenario a stable ID. Reference those IDs in each task. Use exact [catalog paths](../tasks.md#read-a-task-file) in activity-first order, not preview render order. Move a task up to change its position; dependencies must refer to earlier tasks. **Check draft** shows coverage and ordered IDs. Resolve open questions before export. Nothing is generated or run.

The pin is the registered checkout’s committed HEAD, not uncommitted changes or the active plan. The handler checks the project identity at that commit. If HEAD moves, review the new revision and explicitly update the pin. Check context again. Validation checks paths against Git, not the working directory. It cannot prove the findings, completeness of coverage, availability of external inputs or suitability of the checks.

The form accepts up to 24 scenarios and 24 tasks, 4096 bytes per field and 128 KiB for the decoded draft measured as JSON. It redisplays edits on validation errors and stale pins. Malformed forms and drafts over the row or total limit are rejected without redisplay. The server stores no draft. Keep secrets out of all fields.

**Export** validates again and downloads a ZIP made in memory. It contains only:

- `.agent-talk/specs/<spec>.md` — request, project, source pin, findings, decisions, behavior, checks and scenario coverage.
- `.agent-talk/tasks/<id>.json` — one [v1 definition](../tasks.md#read-a-task-file) per task. Covered scenarios become acceptance entries. Inputs, output, decisions, simplification and retesting use constraints. Context holds paths; check holds independent domain criteria.

Each file must fit in 64 KiB. Inspect the files separately before copying them into a clean review checkout. Review the diff, order and requested capabilities. The owner selects the **new reviewed commit**, specification ID and ordered task IDs in [private configuration](../hub.md#activate-a-reviewed-plan). The source pin in the specification describes the starting point. Export does not grant registration or execution authority.

## Integration with P1 after authoring access review

Worker 1 / route integrator:

1. Mount GET and POST at `/projects/:id/plan`. Require an explicit, live, revocable **draft author** grant for that project and action on every request. Neither local browsing nor private review grants this access. The current `Browser.call/4` accepts at most three flat fields for Review. Keep that limit for Review and use a separate bounded decoder for the planning form. Resolve the registration on the server. No plan is required.
2. Before dispatch, enforce the private browser host and origin checks. For POST, accept only bounded URL-encoded bodies (512 KiB wire limit), reject ambiguous keys, decode bracketed fields into `conn.body_params` and verify `csrf` against the session and path. Never merge query data. Do not log bodies. The handler does not implement session or CSRF verification.
3. Call `AgentTalk.Planning.call(conn, %{access: :draft_author, project_id: id, project: config.projects[id], catalog: config.catalog, csrf: token})`. The path ID must match. Supply only a form token, never an API credential. GET returns a new form. POST actions are validate, export, repin to a displayed commit, and scenario/task add, remove or move up. Only export can return an attachment. Use the shared private response headers and wrap the HTML fragment in P1’s layout at the handler’s render step. Leave ZIP bytes untouched. Offer navigation only to authorized authors.
4. Exercise direct navigation, normal use, denied project and action, public, read-only, expired and revoked sessions, wrong origin, CSRF, history, keyboard and download behavior through the actual loopback server. Owner approval of the permission boundary and these checks remain open.

## Verification boundary

[Planning tests](../../test/planning_test.exs) use synthetic Plug requests, real Git commits, the v1 validator and a disposable loopback hub. A separate owner fixture transfers the export, registers the reviewed clone and uses the CLI for status, activation and preview. Local task preview checks the dependent task; hub preview must refuse it without verified prerequisite evidence. No tasks run. This does **not** establish browser acceptance.

Follow the [parallel development plan](../implementation-plan.md#parallel-development). Develop against synthetic Plug requests in isolation. Coordinate shared changes through main and connect only this feature after permission review. Check [R4](../mvp-spec.md#r4-inspect-work-and-review-results) before changing any access. Run [baseline checks](../mvp-verification.md#baseline-checks) and test through the real browser and CLI before merge. No live trials or deployment.
