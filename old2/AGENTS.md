# Agent Talk

## Communication

Start with the result. Use short sentences and simple English.
Use active voice. Use one term for each concept.
Do not repeat the request, narrate routine work or restate the plan.
Keep routine reports under 100 words.

Report:
- What changed.
- What you checked.
- What you skipped and any remaining risk.

Preserve necessary detail for specifications, research and risk analysis.
Never hide uncertainty or failures.

## Agent Talk principles

- Keep Agent Talk a minimal, local orchestrator for one person working with coding agents.
- One task, one fresh session, one observable result.
- Use measurements and independent assessments to guide operator-approved improvements.
- Keep the CLI simple. Put development knowledge in prompts and tasks.
- Keep execution authority on the server.
- Store task definitions in Git and execution state in SQLite.
- Access execution state through the loopback API, never directly through SQLite.
- Design for one operator on a trusted laptop. Leave sign-in to GitHub CLI and the agent harnesses.
- Keep prompts immutable and content-addressed. Publish new versions.
- Keep execution, verification and approval separate.
- Never schedule, retry, approve or deploy automatically.
- Prefer deterministic inputs and structured outputs.

## Working in this repository

- Read the relevant specification before changing behavior.
- Ask before adding non-functional requirements such as security, performance or scalability. Explain the trade-off and wait for a decision.
- Reproduce defects before fixing them.
- Test through the actual caller.
- Keep documentation consistent with implemented behavior.
- Describe features and workflows, not software installation.
- Never expose credentials, private prompts or task contents.
- Never change historical prompt files.
- Keep changes small enough to review independently.
