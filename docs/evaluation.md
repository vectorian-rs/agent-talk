# Evaluating agent performance

A cheaper attempt can leave more work for a reviewer or fail to deliver a usable result. To decide whether a change helped, compare how often the work passed independent checks, how long delivery took and what it cost, including failed attempts.

## Start with the assignment

Count one assignment for each case given to a configuration. A retry belongs to the original assignment. Keep every assignment in the success rate, even if execution never started. Report first-pass successes separately from successes after correction. Distinguish failed checks from interruptions, unfinished work and missing assessments.

Count an assignment as verified once, when the exact result passes the agreed independent checks. An agent’s verdict or a successful command alone does not establish that the result meets the requirements.

Use [attempt measurements](instrumentation.md#measurements) to trace retries, findings, elapsed time and reported charges. The planned [MVP export](../agent-talk/execution-plans/mvp/05-comparison-export.toml) selects evidence from history. It cannot tell you about unrecorded assignments or establish that a prompt change caused an improvement.

## Compare time and cost

Measure elapsed time from assignment to verification, including approval waits, review and correction. Show time spent on unresolved work separately. A task that failed quickly is not a fast delivery.

Add setup, planning, attempts, tools, infrastructure, review and verification costs across **all** assignments. Count each expense once. Record reviewer time and rates, currency and price date. Keep estimates separate from charges for the same usage. If costs are missing, report known subtotals and mark the total unknown.

Divide total cost by the number of verified assignments. If none passed, report spend and zero verified results instead of a unit cost.

### Example: lower spend, fewer results

These synthetic figures include all costs in USD. Both configurations received the same two assignments.

| Configuration | AUTH-1 | AUTH-3 | Total spend | Verified | Cost per verified result |
| --- | --- | --- | ---: | ---: | ---: |
| Baseline | Passed for $4 | Failed for $2, then passed for $3 | $9 | 2/2 | $4.50 |
| Candidate | Passed for $2 | Failed for $3 | $5 | 1/2 | $5.00 |

The candidate spent $4 less but left AUTH-3 unresolved. Its failed attempt still cost $3. These results do not justify switching.

## Test one change on unseen work

A controlled trial is a post-MVP proposal, not a feature of the export. For example, a planning prompt might overlook an email scanner opening a one-use sign-in link. Test whether asking who can trigger each action prevents that mistake on other tasks.

1. Define the required checks, budget, repetitions, stopping rules and minimum useful improvement before starting. Obtain owner approval for the data, destinations, models and spend before any live trial.
2. Pair each case and repetition across configurations. Keep the starting revision, inputs, permissions, tools, model and checks fixed when testing a prompt. Record both prompt versions. If the model and harness cannot vary independently, compare the bundles.
3. Alternate which configuration goes first. Use fresh sessions and retain every retry. Report pair counts, differences and their spread. Show unmatched cases separately rather than dropping them from the overall results.
4. Use training cases to revise the prompt and validation cases to select a candidate. Freeze it before testing unseen cases. For example, check whether an automated visit can consume a team invitation. Keep held-out feedback out of training, including any [GEPA optimization](gepa.md).
5. Reject changes that fail required checks or expand permissions. Keep the baseline if evidence is incomplete or inconclusive. If delivery is faster but more expensive, report the trade-off. Even when both improve, the developer decides whether to adopt the change.
