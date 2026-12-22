# 5e. Recover an offline GEPA example

Follow the [session rules](../implementation-plan.md#session-rules) after 5d. Read [R3](../mvp-spec.md#r3-keep-local-evidence-for-verification-and-gepa), [prompt replay](../prompts.md#replay-a-composition) and [GEPA](../gepa.md).

- Recover an approved scored training example locally by attempt ID. Reconstruct the candidate from verified immutable files and link the exact case input, generated output, score and actionable feedback.
- Exclude validation, test and incomplete cases from reflection. Respect project permissions and expiry at retrieval. Never export private data or invoke an optimizer.
- Verify R3.S2 with Honeycomb offline, retention enabled and disabled, altered files, expired evidence, missing scores and all dataset splits. Keep training separate from validation and test. Report open [release gates](../mvp-verification.md#release-gates) for step 6.

Defer automated GEPA, Parquet, LiveView and any live provider trial.
