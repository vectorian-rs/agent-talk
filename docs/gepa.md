# Trace a prompt from an attempt to GEPA

Proposal only. Keep tracking independent of optimization. Start with one editable component, `stages/plan`, and synthetic cases.

## 1. Resolve exact bytes, not today's files

At composition, use the same immutable bytes for hashing and rendering. Record the [ordered manifest](instrumentation.md#input-identity) before launch.
Use the logical name as the stable GEPA key. Use the full digest as the version. The filename prefix is a display hint.

| Example field | Value |
|---|---|
| Component | `stages/plan` |
| Source revision | `3a790e60ccfad93233830a8295932603843480ec` |
| Source file | `prompts/stages/5d91d5c4b7f1-plan.md` |
| SHA-256 | `5d91d5c4b7f146c93634b77e50d1994cfcdbb6b71738f24e1cb171e3ed799ff9` |

Resolve public content locally with `git show REV:PATH`. Verify the full digest before decoding UTF-8. Preserve final newlines.
Require clean, retained revisions for the pilot. Reject missing or mismatched bytes. Never fall back to the current branch.
Keep uncommitted candidate bytes once per digest in the authorized experiment directory. Record parent candidate, changed key and attempt IDs.
Keep private references, case text, outputs and feedback in the owning project. The hub stores only opaque references and metrics.
Freeze policy, effective AGENTS.md files, base prompts, order, renderer, harness, model, tools and permissions. Never optimize authority.
For controlled trials, disable implicit instruction loading and supply approved context explicitly where policy permits. Otherwise record observed context or exclude the run.

## 2. Supply GEPA with an evaluator, not a log dump

Use the upstream [optimizer](https://github.com/gepa-ai/gepa/blob/a1c0d0339aaac1b547448c3b7f0aa7eab63ecc47/src/gepa/api.py#L53) and [adapter contract](https://github.com/gepa-ai/gepa/blob/a1c0d0339aaac1b547448c3b7f0aa7eab63ecc47/src/gepa/core/adapter.py#L163) outside the Elixir hub.

| GEPA input | Local source |
|---|---|
| `seed_candidate` | Map `stages/plan` to its verified Markdown text, not its path, hash or combined prompt. |
| `trainset`, `valset` | Freeze distinct case families before optimization. Store case ID, task, fixture revision, expected behavior and rubric version. |
| `evaluate` | Insert candidate text in the original slot. Render and pin the new composition. Run each case from a clean fixture. |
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
5. Review the text diff and evidence before promoting a candidate. Rename with `mix prompts.hash` and review the new pin. Never auto-publish.

## Verification

- Resolve the example after a rename. Reject a changed byte, missing revision or prefix-only match.
- Recompose unchanged inputs byte for byte. Mutate one component. Check its parent link and all frozen fingerprints.
- Interleave retries and failures. Verify case alignment, score direction and diagnostic feedback. Reject missing evidence.
- Confirm held-out cases never enter reflection. Check exported records and hub storage for synthetic private markers.
