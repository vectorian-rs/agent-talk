# Agent Talk

A solo developer must move results between agent sessions and decide what to run next. When a check fails overnight, the developer needs to know where work stopped and why.

Agent Talk runs project-defined workflows and records the evidence needed to improve them. Projects can reuse tasks and workflows, change their defaults and route feedback across workflows without changing Agent Talk.

## First version

- **Prepare together.** Resolve questions with an agent. Inspect the inputs, expected outputs, dependencies and limits before approving one attempt or a larger plan.
- **Run unattended.** Pass selected outputs to dependent tasks. Run independent tasks up to the configured limit. Stop when the work finishes, a task fails or a decision needs the developer.
- **Resume with feedback.** Inspect the failure, approve a correction and continue in the same worktree. Keep completed work and repeat the checks affected by the correction.
- **Learn from attempts.** Use the browser, CLI or local API to inspect progress. Compare exact inputs, prompt versions, outputs, findings, changes, time and available usage data across attempts.

## What success looks like

A check rejects a draft overnight. No dependent task starts. In the morning, the developer can recover the exact draft and findings, approve a correction and see the repeated check pass. The failed and successful checks remain available for comparison without external logs.

The project decides what constitutes a good draft. Automatic optimization is outside the MVP.
