# 5d. Record assessments and compare outcomes

Follow the [session rules](../implementation-plan.md#session-rules) after 5c. Read [R3](../mvp-spec.md#r3-keep-local-evidence-for-verification-and-gepa) and the [page map](05a-dashboard.md#page-map).

Use the [authenticated CLI and API](../hub.md#record-independent-checks) for assessments and handoffs. Scored cases are separate work. Browser comparisons require 5b.

## Result

AUTH-4 requires AUTH-1 and AUTH-3. If a reviewer omits evidence for AUTH-1, explain what is missing **before** recording an immutable decision. The reviewer can then supply the missing references without rerunning AUTH-1.

## Record one decision

- For structured profiles, validate the [agent report](../contracts.md#4-result) separately from process exit and assessment. Mark missing or malformed reports incomplete.
- Accept one assessment after a finished attempt. Store case ID, split, fixture revision, expected result, rubric, evaluator, criteria, evidence references, score and actionable feedback. Score required checks passing as 1 and demonstrated failure as 0. Keep infrastructure failures and missing evidence unscored.
- Before accepting `verified`, check whether another task depends on this task in the attempt's own plan revision. If so, require both output and evidence references. Reject a missing or invalid pair without writing a decision, references or an assessment event. Preserve simple standalone assessments.
- Record whether each reference is local or external. Keep external references available without local retention. Never treat missing local content as external. The reviewer must inspect the external result. A digest alone proves neither correctness nor availability. Validate local references against the approved artifacts for this attempt.
- Commit the decision and references together. Keep historical decisions immutable. Flag earlier verified attempts without the required pair as unavailable for handoff. Never fabricate evidence or silently choose another attempt.

## Use the verified result

- Require the owner to select exactly one finished, verified attempt per dependency from the active project and revision. Verify both references at preview and admission. Refuse unavailable local evidence. Bind the selected attempts and references into the task pin. Changing a selection requires fresh approval.
- Pass references, not private artifact contents or sibling tasks. Do not copy changes into a later snapshot. Require a separate explicit request for AUTH-4.
- Group similar attempts by project, agent, profile, model and prompt version on the authenticated comparisons page. Show sample sizes, assessment coverage, duration and reported cost separately from verified outcomes. Do not infer success from exit 0. Keep missing values unknown.

## Verify

- Through the CLI and authenticated API, omit either or both references. Correct the refusal with `assess ATTEMPT verified --output REF --evidence REF`. Confirm one decision, no extra launch and no later edits.
- Try a failed or unassessed attempt, wrong task, different project, old revision, extra binding and expired local evidence. Reject each independently. Select the older of two verified attempts and confirm that exact input. Switch to the newer one and reject the previous pin.
- Race two assessments. Check persistence after restart, newest 100, totals, exact replay and altered files for R3.S1. Cover passing, failing and incomplete cases for R3.S2. Test the R4.S1 access boundary on comparisons.
