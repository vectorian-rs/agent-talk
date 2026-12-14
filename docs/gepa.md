# Trace a prompt from an attempt to GEPA

Proposal only. Keep tracking independent of optimization. Start with one editable component, `stages/plan`, and synthetic cases.

## 1. Resolve exact bytes, not today's files

The runner and GEPA use the same [ordered manifest](instrumentation.md#input-identity). Each entry is one path relative to `prompts/`.

~~~json
{
  "components": [
    "base/8843e07b0273-ponytail.md",
    "base/df486f2ddaf8-standard-english.md",
    "stages/5d91d5c4b7f1-plan.md"
  ]
}
~~~

Use `<folder>/<hash>-<slug>.md`. Derive the GEPA key from the folder and slug. Do not duplicate the name and hash in each entry.

1. Use the existing 12-digit SHA-256 prefix. Pin the full SHA-256 once per path in the reviewed catalog. Reject collisions.
2. Pin the ordered paths, tool allowlist and renderer before launch. Verify each file and include the generated policy in the composition digest.
3. The GEPA adapter opens those exact paths with the same reader. It passes verified component text to GEPA.
4. Save each changed candidate under a new hash-prefixed filename. Change only that path in the candidate manifest.
5. Retain all referenced versions. Reject missing or corrupt files. Never resolve a recorded path by slug alone.

For approved private snapshots such as effective AGENTS.md files, use a project-local HMAC-SHA-256 namespace and restricted storage.
Do not snapshot private content without permission. Mark runs with unavailable required inputs ineligible for replay.
Keep private references, case text, outputs and feedback in the owning project. The hub stores only opaque references and metrics.
Freeze policy, effective AGENTS.md files, base prompts, order, renderer, harness, model, tools and permissions. Never optimize authority.
For controlled trials, disable implicit instruction loading and supply approved context explicitly where policy permits. Otherwise record observed context or exclude the run.

## 2. Supply GEPA with an evaluator, not a log dump

Use the upstream [optimizer](https://github.com/gepa-ai/gepa/blob/a1c0d0339aaac1b547448c3b7f0aa7eab63ecc47/src/gepa/api.py#L53) and [adapter contract](https://github.com/gepa-ai/gepa/blob/a1c0d0339aaac1b547448c3b7f0aa7eab63ecc47/src/gepa/core/adapter.py#L163) outside the Elixir hub.

| GEPA input | Local source |
|---|---|
| `seed_candidate` | Map `stages/plan` to its verified Markdown text, not its path, hash or combined prompt. |
| `trainset`, `valset` | Freeze distinct case families before optimization. Store case ID, task, fixture revision, expected behavior and rubric version. |
| `evaluate` | Run the candidate manifest from a clean fixture. Never inject unversioned candidate text. |
| `EvaluationBatch` | Return one approved output and numeric score per case in input order. Include one trajectory per case when requested. |
| `make_reflective_dataset` | Return approved training examples per selected key with `Inputs`, `Generated Outputs` and specific `Feedback`. |

Join attempts to cases and evaluator results by ID, never by row order or task label. Keep retries distinct.
Example: the task rejects blank names. The answer rejects empty strings only. Feedback: “Three spaces still pass. Check whitespace-only input.”
Score each case 1 only when all required checks pass, otherwise 0. Preserve failed criterion IDs and observations.
Do not score infrastructure failures, missing outputs or unknown assessments as model failures. Stop incomplete batches rather than dropping cases.
Keep duration, tokens and cost separate from correctness. Never reward a cheaper incorrect answer.

## 3. Run the smallest useful trial

1. Replay the [manual trial](manual-trial.md) with an approved local answer file and rubric. Verify the manifest reproduces the composed bytes.
2. Add varied training and validation cases. Dry-run one baseline and one deliberate regression through the evaluator before calling GEPA.
3. Approve both model destinations, export fields and call budgets first. Exclude secrets, private reasoning, raw transcripts and validation feedback from reflection.
4. Compare baseline and proposed text on identical validation cases. Record per-case results and regressions. Use untouched cases for the final decision.
5. Review the text diff and evidence before promoting a candidate. Promote the reviewed filename, not a copy. Never auto-promote.

## Verification

- Assert both consumers open the same file and read identical bytes. Change one byte and require a new filename.
- Remove the file. Both consumers must fail, even if a newer version exists.
- Race identical writes and require one intact file. Reject paths outside the catalog and conflicting full digests for one path.
- Recompose unchanged inputs byte for byte. Mutate one component. Check its parent link and all frozen fingerprints.
- Interleave retries and failures. Verify case alignment, score direction and diagnostic feedback. Reject missing evidence.
- Confirm held-out cases never enter reflection. Check exported records and hub storage for synthetic private markers.
