# 5d. Record assessments and compare outcomes

Follow the [session rules](../implementation-plan.md#session-rules) after 5c. Read [R3](../mvp-spec.md#r3-keep-local-evidence-for-verification-and-gepa) and the [page map](05a-dashboard.md#page-map).

- For structured profiles, validate the [agent report](../contracts.md#4-result) separately from process exit and assessment. Mark missing or malformed reports incomplete.
- Accept one assessment after a finished attempt. Store case ID, split, fixture revision, expected result, rubric, evaluator, criteria, evidence references, score and actionable feedback. Score required checks passing as 1 and demonstrated failure as 0. Keep infrastructure failures and missing evidence unscored.
- Compare comparable projects, agents, profiles, models and prompt versions on the authenticated comparisons page. Show sample sizes, assessment coverage, duration and reported cost separately from verified outcomes. Do not infer success from exit 0. Keep missing values unknown.
- Race two assessments. Check persistence after restart, newest 100, totals, exact replay and altered files for R3.S1. Cover passing, failing and incomplete cases for R3.S2. Test the R4.S1 access boundary on comparisons.
