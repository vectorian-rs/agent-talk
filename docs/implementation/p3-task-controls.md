# P3. Preview, run, monitor and cancel a single approved task

**Implemented behind a closed boundary.** Inspect the authorized inputs, explicitly request one fresh attempt, follow it by ID and cancel only that attempt.

## Control one attempt

- At `/projects/:id/tasks/:task` show a safe preview of a task in the activated plan: source, target, binding identities, profile, effective permissions and pins. Explain blockers. Do not render raw prompts, retained tasks, stdin or credentials.
- Reuse [planned-task admission](../../lib/agent_talk/web.ex) and the [existing resolver](../../lib/agent_talk/execution.ex). Require separate grants for preview, attempt read, submit and cancel. Submit only on explicit POST. Recheck both pins, bindings, owner approval and capacity on the server. No browser approval, arbitrary commands, automatic retries or new runner.
- Redirect to `/projects/:id/attempts/:attempt`. Show state, exit and independent decision separately. Refresh manually. Cancel only the selected authorized active attempt by protected POST. A cancellation request is not proof of cleanup.

## Ownership

Own task and attempt handlers, their EEx templates and control tests. Use an independently activated synthetic plan; never consume drafts. If shared admission code must move, identify the minimal extraction for integration rather than duplicating policy. Keep controls unreachable until the owner reviews execution and cancellation access.

## Integration handoff

Use the [P1 layout and routing conventions](p1-project-navigation.md#integration). Local browsing is read-only and optional. It cannot authorize any P3 operation. Check the [project and action grants](../mvp-spec.md#proposed-project-access) separately. Keep the existing private review form limits unchanged.

- [Web](../../lib/agent_talk/web.ex) still validates API requests. Both callers use `Execution.preview/5` and `Execution.submit/3`. A missing binding allows a partial summary but no task pin or submission. The CLI still refuses unresolved or unavailable inputs.
- Preview with `Execution.resolve/5` and `Store.available?/1`. Build an allowlisted display model, not a redacted copy of the CLI payload. Submit through the existing `Store.submit/3` fingerprint and resolver callback. Keep pin and approval checks inside that callback so an identical retry can recover the original ID without launching again.
- Require preview and submit for the run form. Redirect to details only with attempt read; otherwise return a receipt. Require attempt read and cancel for the cancel form. Check the stored planned attempt belongs to the authorized project before display or cancellation. The existing `Store.cancel/1` matches the active ID only; it is not an authorization check. Never fall back to cancelling whichever attempt is active.
- Test two projects with different grants, a non-plan attempt, a grant revoked after preview, and a completed attempt replaced by another before cancel. Verify no cross-project disclosure, extra launch or cancellation of the replacement.

### Connection still required

- After owner approval, route **only** GET and POST on the two paths above to [TaskControls.call/3](../../lib/agent_talk/task_controls.ex) after Web's loopback host and response headers, before the API origin filter and P1 catch-all. The feature delegates exact same-origin forms to `Browser.call/4`. Keep the existing three-field limit: the run form pairs both pins in one field. Add authorized entry links on the project page without granting new access to P1 readers.
- Provide a server lookup for the separate `agent_talk_project` cookie. Return `nil` for unknown or revoked keys, otherwise `%{expires: monotonic_seconds, grants: MapSet.new([{project_id, action}, ...])}`. Actions are `:task_preview`, `:attempt_read`, `:submit` and `:cancel`. Owner decisions remain on grant issuance, lifetime, revocation and the permitted project/action pairs. Neither Review nor local browsing is an issuer.
- [Handler tests](../../test/task_controls_test.exs) use synthetic sessions, registered Git fixtures, real SQLite and the CLI over loopback. No session issuer, route or test bypass ships here. Repeat the scenarios with real browser authorization, scripts disabled, keyboard and narrow screens before requesting merge.

## Acceptance

1. Preview without launching. Reject stale pins, missing evidence, missing approval, forged forms, wrong-project IDs and a review-only session. Show zero new attempts on refusal.
2. Submit twice with the same request ID and inputs. Show one launch and one attempt ID. Reject a conflicting request. Refresh without resubmitting. Verify an exit of 0 does not imply review.
3. Cancel a waiting fixture. Race completion and reject cancellation of a different attempt. Verify no second launch until confirmed cleanup, no retry and no change to approvals. Confirm the CLI sees the same final state.

## Integration

Follow the [parallel development plan](../implementation-plan.md#parallel-development). Develop against synthetic Plug requests in isolation. Coordinate shared changes through main and connect only this feature after permission review. Check [R4](../mvp-spec.md#r4-inspect-work-and-review-results) before changing any access. Run [baseline checks](../mvp-verification.md#baseline-checks) and test through the real browser and CLI before merge. No live trials or deployment.
