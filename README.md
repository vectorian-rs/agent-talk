# Agent Talk

Agent Talk is a project management system for software development with AI coding agents. Our goal is to turn ideas into working software that meets agreed requirements.

We want teams to be able to change AI platforms without losing their plans, rules or history. By linking each change to its instructions, cost and review, we can ask: **Which way of working delivers verified software with less time and expense?**

## Why we are building Agent Talk

A coding agent can write a change faster than a reviewer can check it. We call low-quality AI output that looks convincing **AI slop**. A patch can duplicate existing code. A test can confirm the implementation without checking what the user needs. A report can claim success without evidence.

If we measure only the time to write code, we miss the work we pass on to the reviewer.

### An example: sign in by email

> Let me sign in with a link in my email. The link should work only once.

An agent builds the feature. You open the link, sign in and try the link again. The application refuses the second attempt. The test passes.

Some email services open links to check for threats. If the scanner opens the link first, the user receives a link that no longer works.

The request left one question open: **What counts as using the link?**

We decide that opening the link should show a confirmation page. Only the user’s confirmation should sign them in.

### Why the tools we use leave a gap

An issue tracker says “done.” Git shows the change. A Markdown file describes the rules. An agent’s conversation explains a decision.

The next developer still has to connect those records. Which instructions did the agent use? Did anyone check the scanner case? What still needs work?

## The idea: one small system to coordinate the work

Agent Talk should connect each requirement to the work, the checks and the reviewer’s decision. We want to do this in **a few thousand lines of code at most**. One application should coordinate the work without a separate workflow for every model or provider.

The design separates four things:

- A **task** describes one result and how to check it. It is **atomic** if a reviewer can accept or reject that result independently.
- A **prompt** gives the agent reusable instructions. A **skill** packages instructions and sometimes tools for a particular activity.
- A **harness** connects an AI model to the information and tools it needs.
- An **API** gives clients and agents a common way to request work and inspect results. In the planned system, the server checks permissions before it runs a task.

You choose which task to start. Each run is an **attempt**. We want a **durable workflow**: after a restart, another agent should be able to see which attempts passed review, which failed and what remains.

## How we manage the work

### Plan

A **specification** records the behavior we expect. A **plan** divides the work into tasks. The sign-in decision gives us two tasks:

| Task | Expected result | How to check it |
|---|---|---|
| Open the link | Show the confirmation page. Keep the link usable. | Open the same link in two browsers. Neither browser should be signed in. |
| Confirm sign-in | Sign in exactly once. | Confirm in the first browser, then in the second. Only the first browser should have access. |

### Build

Start a fresh session for one task. Keep “test both allowed and denied access” in the reusable prompt. Keep “confirm the same link in two browsers” in the task. Ask an independent reviewer to check the change against the specification.

### Deploy

Approve a specific version for release. On the running application, send a link to a test account that uses an email scanner. Verify that the user can still sign in exactly once.

## How we improve the process

Fixing the sign-in plan solves one problem. Can we prevent the same mistake on the next project?

1. **Choose a prompt.** Review the instructions for planning a feature.
2. **Run one task.** For example, “Plan how to test a sign-in link that works only once.”
3. **Keep a durable log.** Record the prompt version, duration and command status. If the plan misses the scanner, record a failed review even if the command succeeded.

### Why measure the whole process?

We want to compare models, harnesses and prompts across vendors and versions over time. That requires **instrumentation**: recording which versions ran, how long each step took, what it cost and what passed review. **Observability** means we can use those records to explain a result.

| Decision | What to compare |
|---|---|
| Switch model providers? | Run the same tasks with each model. Include failed attempts, reviews and corrections in the cost per verified result. |
| Upgrade the harness? | Keep the model and prompt fixed. Check whether the new version reduces tool failures without introducing defects. |
| Add a skill? | Compare the same tasks with and without the skill. Does it prevent enough errors to justify the extra cost? |
| Adopt a new planning prompt? | Check whether it catches the scanner case earlier and reduces rework during implementation and review. |

When a vendor releases a new version, repeat the comparison against the same requirements. If the vendor bundles the model and harness, compare the complete systems. Keep a faster approach only if it still meets the requirements.

### How to improve a prompt

Our [proposed trial](docs/gepa.md) uses **GEPA**, a tool that suggests prompt changes from examples and feedback. Given “The plan assumes a person opens the link first,” it might suggest “Identify which people or automated services can trigger each action.”

Test both prompts on new cases, such as a one-use invitation to join a team. Keep the model, harness, tools and checks the same. Repeat the comparison. If the results are inconclusive, keep the current prompt. The project owner decides whether to adopt a change.

## What you can do today

The current Elixir application lets you:

- Define tasks, preview instructions and reuse prompts across projects.
- Run a local command with a reviewed prompt and record an independent assessment.
- Look up the prompt version, duration, command status and assessment later.
- Inspect usage and estimated cost when the Pi coding agent reports them.

Keep the plan and review notes with the project. The log does not contain command output. Server execution from a saved plan, recovery of plan progress and GEPA optimization are not available yet.

**[Follow the complete email sign-in example](WORKFLOW.md)** to see the specification, all seven tasks and the checks for a development release.

[Task definitions](docs/tasks.md#read-a-task-file) · [Reusable instructions](docs/prompts.md) · [Command reference](docs/hub.md#command-reference) · [Project status](docs/mvp-verification.md)

## References

These studies inform our design. They do not measure Agent Talk. See [the findings, limitations and experiments we propose](docs/research/agent-workflows.md).

1. [“An Endless Stream of AI Slop”](https://arxiv.org/abs/2603.27249v4) — What work falls to reviewers?
2. [MergeReady-Bench](https://arxiv.org/abs/2612.02506v1) — What can passing tests miss?
3. [Evaluating AGENTS.md](https://arxiv.org/abs/2602.11988v3) — When do project instructions justify their cost?
4. [SkillsBench](https://arxiv.org/abs/2602.12670v4) — When do curated skills help?
5. [Freehand](https://arxiv.org/abs/2612.02442v2) ([Microsoft repository](https://github.com/microsoft/FreeHand)) — Does the best harness depend on the model?
6. [Agentic Harness Engineering](https://arxiv.org/abs/2604.25850v5) — What can we improve besides the prompt?
7. [Skill Issue](https://arxiv.org/abs/2609.12742v1) — Can we distinguish an optimized instruction from a lucky run?
