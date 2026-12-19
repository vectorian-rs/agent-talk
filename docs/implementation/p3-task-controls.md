# P3. Preview, run, monitor and cancel a single approved task

**Proposed result:** Inspect the authorized inputs, explicitly request one fresh attempt, follow it by ID and cancel only that attempt.

## Control one attempt

- At `/projects/:id/tasks/:task` show a safe preview of a task in the activated plan: source, target, binding identities, profile, effective permissions and pins. Explain blockers. Do not render raw prompts, retained tasks, stdin or credentials.
- Reuse [planned-task admission](../../lib/agent_talk/web.ex) and the [existing resolver](../../lib/agent_talk/execution.ex). Require separate grants for preview, attempt read, submit and cancel. Submit only on explicit POST. Recheck both pins, bindings, owner approval and capacity on the server. No browser approval, arbitrary commands, automatic retries or new runner.
- Redirect to `/projects/:id/attempts/:attempt`. Show state, exit and independent decision separately. Refresh manually. Cancel only the selected authorized active attempt by protected POST. A cancellation request is not proof of cleanup.

## Ownership

Own task and attempt handlers, their EEx templates and control tests. Use an independently activated synthetic plan; never consume drafts. If shared admission code must move, identify the minimal extraction for integration rather than duplicating policy. Keep controls unreachable until the owner reviews execution and cancellation access.

## Acceptance

1. Preview without launching. Reject stale pins, missing evidence, missing approval, forged forms, wrong-project IDs and a review-only session. Show zero new attempts on refusal.
2. Submit twice with the same request ID and inputs. Show one launch and one attempt ID. Reject a conflicting request. Refresh without resubmitting. Verify an exit of 0 does not imply review.
3. Cancel a waiting fixture. Race completion and reject cancellation of a different attempt. Verify no second launch until confirmed cleanup, no retry and no change to approvals. Confirm the CLI sees the same final state.

## Integration

Follow the [parallel development plan](https://github.com/vectorian-rs/agent-talk/blob/68238e69c3df77a1a22d4d001cc7448f90910fe0/docs/implementation-plan.md#parallel-development) in [#53](https://github.com/vectorian-rs/agent-talk/pull/53). Develop against synthetic Plug requests in isolation. Leave shared routing, permissions, layout and CSS to P1. After P1 lands, update from main and connect this feature only. Check [R4](../mvp-spec.md#r4-inspect-work-and-review-results) before changing any access. Run [baseline checks](../mvp-verification.md#baseline-checks) and test through the real browser and CLI before merge. No live trials or deployment.
