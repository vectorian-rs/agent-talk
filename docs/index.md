# Agent Talk

Agent Talk is a minimal, local-only orchestrator for coding agents. It runs on one machine and shows you what each agent is doing and where the time goes.

## Why

I want to understand a team of agents the way I understand a running system. A flame chart shows me where a program spends its time. I want to see where agents wait, repeat work, or need help. I can then change a workflow and [measure whether it improves](concepts.md#workflow-improvement).

## How

The planning agent uses the spec and the project's [workflows](concepts.md#workflow) to write a plan. The Elixir orchestrator runs the tasks in the plan. The timeline shows [each attempt](concepts.md#execution), its result, and how long it took.

| [Planning](planning.md) | Building | Deploying |
| --- | --- | --- |
| Turn an idea into a spec and a plan. | Implement and check the change. | Release the build and check the result. |

The phase names end in **-ing**. The inputs and outputs are nouns, such as idea, spec, and plan.
