# P2. Draft a specification and a detailed execution plan

**Proposed result:** Turn a request into an editable specification and ordered tasks ready for owner review in Git, even without an active plan.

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

## Integration

Follow the [parallel development plan](https://github.com/vectorian-rs/agent-talk/blob/68238e69c3df77a1a22d4d001cc7448f90910fe0/docs/implementation-plan.md#parallel-development) in [#53](https://github.com/vectorian-rs/agent-talk/pull/53). Develop against synthetic Plug requests in isolation. Leave shared routing, permissions, layout and CSS to P1. After P1 lands, update from main and connect this feature only. Check [R4](../mvp-spec.md#r4-inspect-work-and-review-results) before changing any access. Run [baseline checks](../mvp-verification.md#baseline-checks) and test through the real browser and CLI before merge. No live trials or deployment.
