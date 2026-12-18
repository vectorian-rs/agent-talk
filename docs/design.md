# Agent Talk design: from specification to assessment

Agent Talk helps a project owner answer two questions: **What did we ask for? What evidence shows that we got it?** A command can exit successfully even when the result violates a requirement.

## Five concepts

**Plan, Build and Deploy are stages of work.** The five concepts describe the work and how we judge it. In the Plan stage we write the specification and divide the work into tasks. The resulting **plan** can include tasks in all three stages.

![One specification and plan branch into Plan, Build and Deploy. Each branch shows a task, one attempt and an independent assessment. The release review fails because the tests covered a different build.](design.svg)

[Open the full-size tree](design.svg). Read across to compare stages, or down one branch to follow a task. The branches show examples, not automatic transitions.

- **Specification defines correctness.** Describe observable behavior, including what the system must prevent. The same requirements can outlive several implementations.
- **Plan divides responsibility.** List the tasks in dependency order. A reviewer should be able to trace every requirement to the work and checks that cover it. Order does not authorize execution.
- **Task defines one deliverable.** Choose the smallest complete result a reviewer can accept or reject independently. Give a fresh agent the starting point, constraints, acceptance criteria and check. Assume it has not seen the planning conversation.
- **Attempt records execution.** Each attempt runs one task in a fresh session at the owner’s request. Record the inputs and settings the server supplied, the available results and how the run ended. A new attempt does not overwrite the previous one.
- **Assessment records the decision.** An independent reviewer compares the result with the requirements. Record one decision for that attempt or leave it unassessed if evidence is insufficient. Verification does not grant release approval.

Two things support this process without replacing any of the five concepts:

- **Prompts and skills provide reusable expertise.** They guide an activity across tasks. A prompt might tell an agent to test both allowed and denied access. The specification determines who should have access.
- **Evidence demonstrates behavior.** It connects a specific result to an observable check. An agent’s claim that a change works is not an independent check.

## Why the release stops

In the tree, the reviewer confirms that a user can sign in after a scanner opens the link. That verifies the change the reviewer tested. It does not show that the same behavior works in build 42. The release report cites build 41, so the reviewer rejects the report. That is not a finding that build 42 is broken. Its behavior is still unverified.

The Deploy task asks for a readiness report, not a deployment. Even a verified report would still leave the release decision to the owner.

## Where the design comes from

| Project | Principle we adopt |
|---|---|
| [Ponytail](https://github.com/DietrichGebert/ponytail/blob/c01848810e995f356b91dfcf5d1d24fa8c5dda67/skills/ponytail/SKILL.md) | Make the smallest complete change, including the checks it needs. |
| [Paseo](https://github.com/getpaseo/paseo/blob/9ef2f5f61f59f5841f1f823cd02ac5eb0463f595/skills/paseo-handoff/SKILL.md) | Assume the receiving agent has no conversational context. |
| [OpenSpec](https://github.com/Fission-AI/OpenSpec/blob/3a369962f6b0345c59a553a38c7d1fe4ffe85aa0/schemas/spec-driven/schema.yaml) | Describe durable behavior through requirements and scenarios. |
| [Spec Kit](https://github.com/github/spec-kit/blob/ef49c03881f773da55019f50bc41156a6334ec43/templates/tasks-template.md) | Trace requirements through implementation and testing. |
| [Superpowers](https://github.com/obra/superpowers/blob/522986dabe61efd8bee711a6ffe30df679cf6195/skills/writing-plans/SKILL.md) | Identify concrete starting points, interfaces and verification steps. |
| [Agent Talk](contracts.md) | Pin immutable inputs, require explicit authority, reproduce the input to each execution and assess the result independently. |

See the [email sign-in workflow](../WORKFLOW.md) for the full example and the [contracts](contracts.md) for what the server enforces.
