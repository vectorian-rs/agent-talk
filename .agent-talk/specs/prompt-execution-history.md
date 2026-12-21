# Prompt execution history

The hub already stores attempts, public prompt manifests when composed, optional Pi summaries and independent decisions. Review shows permitted results and checks. The global attempts list does not connect an activity across prompt versions to its reviews.

R1. A registered project MUST show its own attempts newest first, including earlier plans and work without a plan.
- WHEN two projects have attempts, THEN opening History from either project lists only that project's dates, activities, composition versions, observed models, durations, estimated costs, process states, exits and verification outcomes.
- WHEN I select an activity, THEN I can find different versions of that activity together without unrelated activities.

R2. Each attempt MUST open its existing review with recorded execution details.
- WHEN I follow an attempt, THEN I can inspect project, task, profile, ordered versioned component paths, composition and catalog digests, renderer, harness and model information, measurements, result and independent evidence where available, and return to the activity history.
- WHEN a manifest is incomplete or measurements are absent, THEN known fields remain visible and missing values stay unknown. Never reconstruct history from the current catalog or registration.
- WHEN retention excludes a result, THEN history cannot recover it. Task bodies, raw inputs, credentials and private prompts MUST NOT appear.

R3. Execution and independent assessment MUST remain separate.
- WHEN three commands exit zero and only two are assessed, THEN I see verified, failed and unassessed respectively.
- WHEN a command exits nonzero, THEN I see its exit without an inferred assessment.

History shows the requested Pi thinking level when configured. The hub does not establish final model input, actual reasoning effort, delivery (including PR creation) or operator acceptance. History does not collect new data, compare automatically, attribute causes, change planning or trigger execution or approval.
