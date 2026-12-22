# Evaluate a planning prompt with GEPA

This optional experiment evaluates how a specification becomes an [execution plan](contracts.md#execution-plan-and-tasks). Scores and dataset splits are not part of a task or its review. This proposal uses synthetic cases. The owner selects the model, approves each export and sets the call budget.

The proposed trial changes one Markdown prompt: `plan/create-plan`. GEPA suggests edits to the text, not to a skill package. Save each candidate as a new [`<hash>-<slug>.md` file](prompts.md#publish-a-prompt). Keep the original for comparison and replay. Only the owner can select a replacement. Command tracking works independently.

## 1. Recover the prompt

Read the [attempt manifest](instrumentation.md#input-identity). Each component path starts at `prompts/`.

```json
{
  "components": ["base/8843e07b0273-ponytail.md", "base/df486f2ddaf8-standard-english.md", "plan/03305d06e5f4-create-plan.md"]
}
```

1. Load the recorded catalog. Check its full SHA-256 digest and renderer ID.
2. Use the [replay reader](prompts.md#replay-a-composition) for execution and evaluation. Read the files in manifest order.
3. Check each file against its full digest in the catalog. Reject missing files, changed bytes and prefix collisions.
4. Check the composition digest. Include the tool policy in this check.
5. Derive each GEPA key from the folder and slug in `<folder>/<hash>-<slug>.md`. The hash contains 12 hexadecimal digits.

Keep the base prompts, order, renderer, tool policy, harness, model, tools and permissions fixed.
Keep the effective `AGENTS.md` instructions fixed. Supply them explicitly if project policy permits.
Otherwise, record the instructions that the harness loads. Exclude cases with unknown required inputs.

Obtain permission before saving private inputs. Use project keys and HMAC-SHA-256 for private identifiers.
Follow the [MVP retention rules](mvp-spec.md#r3-keep-local-evidence-for-verification-and-gepa) for approved local cases, outputs and feedback.
Exclude private content from telemetry.

## 2. Configure the evaluator

Run the [optimizer](https://github.com/gepa-ai/gepa/blob/a1c0d0339aaac1b547448c3b7f0aa7eab63ecc47/src/gepa/api.py#L53) and [adapter](https://github.com/gepa-ai/gepa/blob/a1c0d0339aaac1b547448c3b7f0aa7eab63ecc47/src/gepa/core/adapter.py#L163) outside the Agent Talk hub.

| GEPA interface            | Required data or action                                                                                                   |
| ------------------------- | ------------------------------------------------------------------------------------------------------------------------- |
| `seed_candidate`          | Set `plan/create-plan` to the verified Markdown text of that component.                                                   |
| `trainset`, `valset`      | Separate case families before the trial. Record each case ID, task, fixture revision, expected result and rubric version. |
| `evaluate`                | Start each case with a clean fixture. Load the candidate from its verified manifest.                                      |
| `EvaluationBatch`         | Return one approved output and numeric score per case in input order. Include one trajectory per case on request.         |
| `make_reflective_dataset` | Return approved training examples for each key. Include `Inputs`, `Generated Outputs` and `Feedback`.                     |

Match each result to its case ID and attempt ID. Give each retry a separate attempt ID.
Score a case 1 if all required checks pass. Score it 0 if a required check fails.
Record each failed criterion and the observed result. Report duration, tokens and cost separately.
Stop the batch if infrastructure fails or evidence is missing. Leave those cases unscored.

Example: the plan checks empty names. The form still accepts three spaces.
Feedback: “The form accepts three spaces. Add a check for whitespace-only names.”

## 3. Run the trial

1. Replay the [manual trial](manual-trial.md) with an approved local answer and rubric. Check the exact prompt bytes.
2. Test the evaluator with the baseline and a deliberate regression. Check the expected scores before calling GEPA.
3. Obtain approval for both model destinations, export fields and call budgets.
4. Limit reflection to approved training data. Exclude secrets, private reasoning, raw transcripts and validation feedback.
5. Save each changed prompt under a new hash-prefixed filename. Update its catalog entry and manifest reference. Retain all referenced versions.
6. Compare both prompts on the same validation cases. Record each result and regression. Reserve separate cases for the final test.
7. Ask the owner to review the diff and results. Select the reviewed filename only after approval.

## Verification

- Check that both readers return identical bytes. Change one byte. Require a new filename.
- Remove a file. Check that both readers fail even when a newer version exists.
- Publish identical files concurrently. Check the resulting file. Reject paths outside the catalog and conflicting digests.
- Reproduce the baseline bytes. Change one component. Check its parent reference and all fixed fingerprints.
- Interleave retries and failures. Check case IDs, scores, feedback and missing evidence.
- Check that reflection excludes validation and test cases. Check exports and local storage against the approved retention policy.
