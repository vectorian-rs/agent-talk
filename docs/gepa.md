# Trace a prompt from an attempt to GEPA

Proposal only. Keep tracking independent of optimization. Start with one editable component, `stages/plan`, and synthetic cases.

## 1. Resolve exact bytes, not today's files

Use a project-local content store. The exact bytes determine the entire filename. Git history is not required for lookup.
Keep the logical component name in the [ordered manifest](instrumentation.md#input-identity), not in the object filename.

Example: the current `stages/plan` prompt resolves to this immutable object:

~~~text
objects/sha256/5d91d5c4b7f146c93634b77e50d1994cfcdbb6b71738f24e1cb171e3ed799ff9
~~~

1. Read the selected prompt once. Hash the exact bytes, including final newlines. Never hash its path, role or Git revision.
2. Write those bytes to a temporary file. Publish atomically without overwriting an existing object. Verify any existing object before reuse.
3. Record the component key, position and full digest before launch. Compose from those same bytes. Retain objects while any manifest references them.
4. For replay, load by digest alone. Verify the bytes before decoding UTF-8. Reject missing or corrupt objects without consulting the checkout.
5. Store each proposed edit the same way. Record parent candidate, changed key and attempt IDs separately. Identical bytes share one object.

The current short, hash-prefixed Markdown names support authoring only. The proposed store never uses those prefixes as addresses.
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

- Rename the source and verify the address stays fixed. Change one byte and require a new address. Replay both without Git.
- Race identical writes and require one intact object. Reject missing, corrupt and prefix-only addresses.
- Recompose unchanged inputs byte for byte. Mutate one component. Check its parent link and all frozen fingerprints.
- Interleave retries and failures. Verify case alignment, score direction and diagnostic feedback. Reject missing evidence.
- Confirm held-out cases never enter reflection. Check exported records and hub storage for synthetic private markers.
