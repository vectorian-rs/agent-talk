# P2. Draft a specification and a detailed execution plan

**Local browser workflow.** Turn a request into an editable specification and ordered tasks ready for owner review in Git, even without an active plan.

## Prepare a draft

- At `/projects/:id/plan`, start from a request, a registered project and a pinned source revision. Support manual refinement of observable MUST/WHEN/THEN scenarios, including refusals. Keep unresolved decisions visible.
- Capture repository findings, decisions, context, constraints, dependencies, expected inputs and output, simplification, retesting and independent domain checks in [existing task fields](../tasks.md#read-a-task-file). Show which tasks cover each scenario. Require human review of coverage; structural validation cannot prove it.
- Validate the ordered set with [TaskDefinition](../../lib/agent_talk/task_definition.ex). Offer the proposed Markdown and one v1 JSON file per task for explicit export. Show the ordered IDs for owner registration. No second task schema or plan file. Export does not write into the registered checkout, commit, activate, approve or execute tasks.

## Generate from a feature request

1. Choose **Projects → project → Plan → New feature**. Enter a name, ID, plain-English request and optional context or constraints. Reserve three characters for task suffixes: use 1–37 ASCII letters, digits, underscores or hyphens. Select a registered standalone execution profile that retains output and has no report contract.
2. **Preview specification** shows the instructions, supplied input and expected `.agent-talk/specs/<feature-id>.md` path. Only **Run specification generation** submits the request. As with **Run a prompt**, the command runs in the registered working directory, not an isolated snapshot. Use a suitable read-only command. The source pin does not guarantee a clean working tree.
3. Keep the form open. Inspect the retained result in the linked Review tab. After a successful run, use **Import result** to replace the specification, scenarios and tasks in this form. Failed, malformed or unavailable output cannot replace the draft. Imports require the same profile, source and prompt input. A generated draft is not approval.
4. Check the scenarios and edit the specification. Verify repository findings and include real paths at the pin. Resolve open questions. **Preview execution plan** supplies the edited specification and findings to `@plan`, which has no external tools. Check the supplied schema, settings and prompt references. Run and import separately. This import replaces tasks only.
5. Follow the coverage links. Fix gaps and review prerequisites, outputs, checks and task profile settings, especially any pending harness or model. Check the draft, then export. Generated tasks use `.agent-talk/tasks/<feature-id>-01.json`, `-02.json` and so on. Git review and activation remain separate.

Generation inputs including the schema and references must fit 64 KiB. Output must fit the existing 64 KiB retention limit. The workspace consumes strict JSON, not Markdown fences or surrounding prose. The specification response fills the editor fields; the ordered plan response contains v1 tasks, not another plan file.

## Review in the project UI

Show three linked views of the same definitions, not three separate documents. Use the existing draft and active plan data. Label the draft and the active revision clearly.

- **Specification — What must be true?** Read requirements, scenarios, decisions and open questions. Show the tasks covering each scenario and flag gaps.
- **Plan — In what order?** Show ordered tasks, dependencies and blockers. Link each task to its details.
- **Task — What result will demonstrate success?** Show the activity, target, prerequisite references, expected result and acceptance checks as a readable summary. Link back to the relevant scenarios and plan. Do not expose private execution inputs.

Use the links on one page to review the last submitted draft or the pinned active plan, including blocked tasks. **Check draft** refreshes the review after edits. For an active plan, match each exported scenario to the exact acceptance text in each pinned task, not the list of task IDs in the specification. Unstructured specifications remain readable as text with unknown coverage. Do not infer missing checks from private instructions. Do not require opening Markdown, JSON or a ZIP. Reading a definition is not approving it, running it or assessing an attempt.

## Worked example: prompt execution history

**Request:** When I change a prompt, I want to see what happened on earlier runs without searching through conversations.

| Requirement | What to check in the UI |
|---|---|
| R1 | Select an activity and see its previous attempts in this project, newest first. |
| R2 | Open an attempt and see the exact prompt version used, even after a new version is published. |
| R3 | Inspect the independent decision and available findings. Show “Unassessed” when there is no decision. |
| R4 | Inspect two outcomes together. Distinguish command exit from independent assessment. |

Use **Projects → project → Plan**. Enter the request and four scenarios above. Start with T1 for the attempt list and prompt versions (R1, R2), and T2 for review findings (R3), dependent on T1. Select **Check draft** and find **R4: Missing coverage**. Use **Add Task** to define T3 for the comparison, set its scenario to R4 and its dependencies to T1 and T2. Check the draft again, follow R4 to T3 and back, and check the same links after activation.

For T3, use two attempts that both exited successfully. One passed independent review and the other failed. The UI must make that difference clear. This example needs no rankings, new trials or automatic prompt changes.

## Ownership

Own the planning handler, its EEx templates and planning tests. Use bounded forms and escaped text. Use the existing prompt runner. No background agent, stored private drafts or separate operator login.

## Acceptance

1. Start without a plan. Refine one requirement, add a refusal and a dependency, and inspect both checks. Show unresolved inputs rather than guessing. Preserve edits on validation errors.
2. Reject invalid IDs, dependency order, missing context, oversized data and stale source. Start from a registered project without a sign-in step. Manual editing and export do not change the registered Git tree, active plan or attempts.
3. Transfer the exported definitions to a disposable Git fixture. In a separate owner step, register, activate and preview them through the real CLI. Verify the intended order, inputs and checks. No execution.

## Using the draft editor

Select **Projects → project → Plan** or open `/projects/:id/plan` directly. The [handler](../../lib/agent_talk/planning.ex) renders a form, not a saved draft. Start with a feature request, then add scenarios and tasks as needed. Use **MUST NOT** for refusals (start the MUST field with NOT). Give each scenario a stable ID. Reference those IDs in each task. Choose an activity from the prompt field suggestions or copy its exact [catalog path](../tasks.md#read-a-task-file) from the expandable list. Append optional paths separated by spaces. The activity comes first even if preview renders the base first. Move a task up to change its position; dependencies must refer to earlier tasks. **Check draft** shows coverage and ordered IDs. Resolve open questions before export. Manual drafting requires no agent.

For each dependency, identify the expected references in **Required inputs and formats**. A verified result transfers references, not source edits. If B needs code from A, record the gap in open questions. Integrate reviewed changes in Git first. Plan remaining work at the new commit and check paths, dependencies and inputs again. Progress does not transfer.

The pin is the registered checkout’s committed HEAD, not uncommitted changes or the active plan. The handler checks the project identity at that commit. If HEAD moves, review the new revision and explicitly update the pin. Check context again. Validation checks paths against Git, not the working directory. It cannot prove the findings, completeness of coverage, availability of external inputs or suitability of the checks.

The form accepts up to 24 scenarios and 24 tasks, 4096 bytes per field and 128 KiB for the decoded draft measured as JSON. It redisplays edits on validation errors and stale pins. Malformed forms and drafts over the row or total limit are rejected without redisplay. The server stores no draft. Keep secrets out of all fields.

**Export** validates again and downloads a ZIP made in memory. It contains only:

- `.agent-talk/specs/<spec>.md` — request, project, source pin, findings, decisions, behavior, checks and scenario coverage.
- `.agent-talk/tasks/<id>.json` — one [v1 definition](../tasks.md#read-a-task-file) per task. Covered scenarios become acceptance entries. Inputs, output, decisions, simplification and retesting use constraints. Context holds paths; check holds independent domain criteria.

Each file must fit in 64 KiB. Inspect the files separately before copying them into a clean review checkout. Review the diff, order and requested capabilities. Select the **new reviewed commit**, specification ID and ordered task IDs in [private configuration](../hub.md#activate-a-reviewed-plan). The source pin in the specification describes the starting point. Export does not grant registration or execution authority.

## Local integration

The [operator](../design.md#one-operator-one-laptop) should be able to open planning directly from a registered project. No separate permission to draft or export is needed. The server resolves the project and checks the source revision.

GET requires no Origin. POST requires the exact loopback origin, URL-encoded body (512 KiB maximum), unique canonical fields and a path-bound CSRF token. No query parameters. The page uses same-origin referrers so native form POSTs send the origin. Review retains its three-field decoder. Only HTML goes through the shared project layout.

## Verification boundary

[Planning tests](../../test/planning_test.exs) exercise the loopback route, including unknown projects and forged forms, stale commits and deterministic ZIP download. Run `mix test test/planning_test.exs --seed 27` for real loopback requests to a synthetic command, including two unrelated features, a missing coverage correction and invalid or failed output. A separate owner fixture transfers the export to a disposable clone, commits it and registers the reviewed revision. CLI activation and preview check the first task. Local preview checks the dependent task; hub preview refuses it without verified prerequisite evidence. No tasks run.

Repeat the [browser checks](https://github.com/vectorian-rs/agent-talk/pull/55) on the normal local hub before release.
