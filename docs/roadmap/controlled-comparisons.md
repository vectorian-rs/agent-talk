# Compare delivery under matched conditions

The fastest successful attempt at an email sign-in task can hide failures and extra review. Before changing the model, account for both. Compare the same work from assignment through independent verification.

The [MVP export](../../agent-talk/execution-plans/mvp/05-comparison-export.toml) would let a developer select examples from history. Historical summaries are not controlled trials. Neither an exit code of zero nor an agent’s verdict proves independent verification.

This post-MVP proposal starts with a reproducible local report from synthetic records. Use the [attempt measurements](../instrumentation.md#measurements) where available. Supply assignments, independent assessments, review time and prices explicitly when missing. Do not start tasks or require a telemetry service. Each live trial requires separate owner approval.

## Define a pair before starting

1. Give each case and repetition one assignment per configuration. Freeze requirements, starting revision and data, permissions, time and spend limits, rubric and independent checks. Record assigned cases even when no attempt starts.
2. Record the date, vendor, configured and observed model, harness, tools, settings, prompt versions, skills and effective instructions. Keep unavailable versions unknown. Change one factor. If a vendor bundles model and harness, compare the bundles.
3. Set repetitions and stopping rules in advance. Alternate execution order in fresh sessions. Link every attempt, correction and assessment to its assignment. Do not select only the best retry. Keep unmatched cases visible outside paired estimates.

## Report the result

- Per configuration, show assigned, assessed and verified counts. Count each assignment once: assessed if any attempt has a decision, verified if one passes independent review. Use all assignments as the denominator. Distinguish first-attempt success, demonstrated failures, interruptions, missing evidence and unfinished work.
- Show each paired difference, sample size and spread. Measure elapsed time from assignment to verification, including waiting and rework. Show time spent on unresolved work separately. Do not count it as a fast completion.
- Count setup, planning, all attempts, tools, infrastructure, review, correction and verification once. Record reviewer minutes and agreed rates separately. Keep usage, price date, currency and reported charges distinct. Do not add a price estimate to a charge for the same usage.
- Divide total delivery cost across all assignments by verified assignments. If none pass, show spend and zero verified results, not a unit cost. If cost inputs are missing, show known subtotals and mark total cost unknown. Show missing coverage and regressions before claiming improvement.

## Check the report independently

Use these synthetic USD totals with all costs known. Each side has two assignments, AUTH-1 and AUTH-3, each with its own fixed fixture.

| Configuration | AUTH-1 | AUTH-3 | Verified | Cost per verified result |
|---|---|---|---|---|
| Baseline | Verified for $4 | Failed for $2, then verified for $3 | 2/2 | $4.50 |
| Candidate | Verified for $2 | Failed for $3 | 1/2 | $5.00 |

The candidate spent less but did not deliver equivalent results. Require the report to show the failed check, not recommend switching. Repeat with zero passes, missing prices, an unassessed assignment and mismatched fixtures. Check the same report after restart with tracing off. Keep private inputs and feedback out of the report.

For comparisons across vendors or time, rerun the baseline alongside the candidate when available. Label historical results separately. Never attribute a price change to better task execution.
