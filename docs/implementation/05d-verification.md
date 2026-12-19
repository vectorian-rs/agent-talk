# 5d. Record one task review decision

This increment records a review decision for one finished attempt using `assess`. A [specification review](../contracts.md#specification-review) instead checks an integrated candidate and remains outside this API. Neither grants authority to deploy.

Follow the [session rules](../implementation-plan.md#session-rules) after 5c. Read [R3](../mvp-spec.md#r3-keep-local-evidence-for-verification-and-gepa) and the [page map](05a-dashboard.md#page-map).

Use [private review](../hub.md#review-in-the-browser) or the [authenticated CLI and API](../hub.md#record-independent-checks). Keep external references in the CLI. Defer comparisons and scored cases.

## Result

AUTH-4 requires AUTH-1 and AUTH-3. If a reviewer omits evidence for AUTH-1, explain what is missing **before** recording an immutable decision. The reviewer can then supply the missing references without rerunning AUTH-1.

## Record one decision

- For structured profiles, validate the [agent report](../contracts.md#artifacts) separately from process exit and assessment. Mark missing or malformed reports incomplete.
- Accept one explicit assessment after a finished attempt. Never infer acceptance from the exit status. Leave uncertain results unassessed.
- Before accepting `verified`, check whether another task depends on this task in the attempt's own plan revision. If so, require both output and evidence references. Reject a missing or invalid pair without writing a decision, references or an assessment event. Preserve simple standalone assessments.
- Record whether each reference is local or external. Keep external references available without local retention. Never treat missing local content as external. The reviewer must inspect the external result. A digest alone proves neither correctness nor availability. Validate local references against the approved artifacts for this attempt.
- Commit the decision and references together. Keep historical decisions immutable. Flag earlier verified attempts without the required pair as unavailable for handoff. Never fabricate evidence or silently choose another attempt.

## Use the verified result

- Require the owner to select exactly one finished, verified attempt per dependency from the active project and revision. Verify both references at preview and admission. Refuse unavailable local evidence. Bind the selected attempts and references into the task pin. Changing a selection requires fresh approval.
- Pass references, not private artifact contents or sibling tasks. Do not copy changes into a later snapshot. Require a separate explicit request for AUTH-4.

## Verify

- Through the CLI and authenticated API, omit either or both references. Correct the refusal with `assess ATTEMPT verified --output REF --evidence REF`. Confirm one decision, no extra launch and no later edits.
- Try a failed or unassessed attempt, wrong task, different project, old revision, extra binding and expired local evidence. Reject each independently. Select the older of two verified attempts and confirm that exact input. Switch to the newer one and reject the previous pin.
- Race two assessments. Check persistence after restart, newest 100, totals, exact replay and altered files for R3.S1. Exercise R4.S1 with and without review access. Leave scored R3.S2 cases for later.
