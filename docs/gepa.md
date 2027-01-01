# GEPA

GEPA uses LLM-based reflection and Pareto-efficient evolutionary search to optimize text parameters, including prompts, code, agent architectures, and configurations.

## Relevance to Agent Talk

GEPA is an optional use of attempt history, outside the MVP. Agent Talk does not need an optimizer to execute a workflow.

Skills and prompts (natural-language instructions and best practices for working with a specific codebase) are text artifacts too. GEPA can optimize them: the evaluator runs a coding agent on real tasks from the repository and scores whether it resolves them; the optimized skills must generalize to unseen tasks.

## Actionable Side Information (ASI)

GEPA makes diagnostic feedback a first-class part of the evaluator contract. ASI provides a uniform interface for sharing diagnostics, including rendered images that let a vision-language model (VLM) inspect its own output. During reflection, the proposer uses this feedback to diagnose failures and propose targeted fixes.

## GEPA operating modes

GEPA supports three optimization modes, depending on whether you provide a training dataset and a validation set (`valset`):

1. Single-Task Search: "Solve one hard problem." No dataset needed; the candidate is the solution, and the evaluator scores it directly (no example argument). For example, in circle packing, the artifact is the packing algorithm code and the evaluator returns the score plus geometric diagnostics as ASI. This is the mode that prior LLM-evolution frameworks like AlphaEvolve and OpenEvolve operate in.

2. Multi-Task Search: "Solve a batch of related problems with cross-transfer." You provide a dataset of related tasks. GEPA can reuse insights from one task to improve solutions to others.

3. Generalization: "Build a skill that transfers to unseen problems." You provide both a training dataset and a held-out validation set; the optimized artifact (a prompt, an agent, a policy) must generalize to unseen examples. This is the mode that GEPA's prompt optimization operates in. It generalizes the pattern to any text artifact, abstracting over traditional machine learning and program synthesis. For example, in agent architecture discovery, the artifact is the entire agent, the training and validation sets contain ARC-AGI puzzles, and the evaluator runs the agent and returns its errors as ASI. The same mode also powers cloud scheduling policy discovery, where the artifact is an algorithm that must generalize across unseen infrastructure scenarios.

## References

- [GEPA documentation](https://gepa.dev/)
- [GEPA: Reflective Prompt Evolution Can Outperform Reinforcement Learning](https://arxiv.org/abs/2507.19457)
