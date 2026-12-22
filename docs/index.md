# Agent Talk

Agent Talk is a minimal, local-only orchestrator for coding agents. It runs on one machine and shows you what each agent is doing and where the time goes.

## Why

I want to understand a team of agents the way I understand a running system. A flame chart shows me where a program spends its time. I want the same visibility into how agents work so I can spot bottlenecks and cut unnecessary steps.

## How

Elixir manages long-running agent processes. For each task, the orchestrator [selects the prompts and context](concepts.md) the agent needs. Prompt files are plain text and under version control. The workflow has three phases:

| [Planning](planning.md) | Building             | Deploying          |
| ----------------------- | -------------------- | ------------------ |
| Plan and spec out       | Implement and verify | Release and verify |

Processes use the **-ing** form. Inputs and outputs are nouns: planning turns an idea into a spec, then a plan.
