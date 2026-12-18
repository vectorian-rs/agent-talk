# 8. Test one change on unseen work

A plan that assumes a person opens a sign-in link first can miss an email scanner. Would a different planning prompt prevent that mistake without increasing review time or cost?

Use the [step 7 comparison report](07-comparisons.md). The first deliverable is a synthetic trial record and an independent check of the decision, not an optimizer. Follow the [session rules](../implementation-plan.md#session-rules). No provider calls, exports or changes to active profiles.

## First experiment: planning prompt

1. **Reproduce the failure.** Use a synthetic plan that consumes the link on opening. Reviewers must reject it even if the command exits successfully. Check the rubric also accepts a plan that separates opening from one-time confirmation and tests both.
2. **Freeze the trial.** Separate case families into training, validation and final test before proposing changes. Set the repetitions, budget, stopping rules, required checks and minimum useful improvement. Keep validation and final feedback out of training.
3. **Change one instruction.** Compare the pinned `plan/create-plan` with a candidate asking who or what can trigger each action. Record both compositions and keep the original replayable. Hold model, harness, tools, project instructions, permissions and independent checks fixed. Do not edit a published prompt.
4. **Test transfer.** Use validation to select a candidate. Freeze it before the final test. For a one-use team invitation, check that an automated visit cannot join the team or consume the invitation. Reserve undisclosed variants for the final test. Hide configuration labels from reviewers when possible.
5. **Record the decision.** Report all assigned pairs, failures, reviewer effort, corrections, elapsed time, cost and uncertainty. Identify the changed version, baseline, evidence and owner decision. A better planning score alone does not prove faster delivery.

## Verify the decision with synthetic results

| Observation | Decision to report |
|---|---|
| Fewer calls but a required check fails or permissions expand | Reject the change. |
| Missing evidence, incomplete costs or inconclusive differences | Keep the baseline. Explain what remains unknown. |
| Equivalent verified behavior, lower cost but longer delivery | Report the trade-off. Apply the same rule if only time falls. |
| Equivalent verified behavior and both measures improve by the agreed margins | Present the result for owner review. Never promote automatically. |

Reproduce the report from the same records with telemetry offline. Check that held-out feedback is absent from candidate inputs. Stop at the agreed budget. An owner must authorize any live trial, including destinations, models, data and spend.

## Later experiments

Choose the next change from observed failures or costs, not from call counts alone. Test one factor at a time: model or harness version, skill, context selection, engineering method, minimal tools or a search/edit interface such as Hashline. For [tool experiments](../research/agent-workflows.md#measure-tool-failures-before-changing-the-tools), check equivalent search scope, stale edits, errors and total verification effort. No new tool is required for this plan.

Use only approved training examples for any [GEPA proposal](../gepa.md). Keep the [rebuild test](../research/agent-workflows.md#the-rebuild-test) separate: freeze the original release, require equivalent independent verification and compare total delivery time and cost. Pair new features to account for knowledge gained during the original build.
