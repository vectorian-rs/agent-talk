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

The [design summary](docs/design.md) follows the work from specification to independent assessment. To run one task, Agent Talk separates four responsibilities:

- A **task** describes one result and how to check it. It is **atomic** if a reviewer can accept or reject that result independently.
- A **prompt** gives the agent reusable instructions. A **skill** packages instructions and sometimes tools for a particular activity.
- A **harness** connects an AI model to the information and tools it needs.
- An **API** gives clients and agents a common way to request work and inspect results. The server checks permissions before it runs a task.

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

Suppose a new model writes the change in half the time, but the reviewer needs two more hours to correct it. A timer on the model call would tell us to switch.

To compare vendors and versions over time, we need **instrumentation**. Record which model, harness and prompt each attempt used, how long each step took, what it cost and what passed review. **Observability** means we can use those records to explain a result.

### Why optimize beyond prompts?

A better prompt can remind an agent to check who opens a link. It cannot make a slow search faster or stop an editor from overwriting a newer change. We need to find where the work goes before we decide what to improve.

| What to investigate | What to compare |
|---|---|
| Models and vendors | Which model meets the same requirements at lower cost, including failed attempts and review? |
| Agents and harnesses | Does a new harness help this model? Does a specialist agent find defects or repeat the first agent’s work? |
| Context selection | Can the agent find the sign-in code from a few relevant file paths instead of reading the whole application? |
| Tool selection | What is the smallest set of tools the task needs? Can we omit all tools when we supply the facts for planning? |
| Tool speed | Do `fd` for finding files and `rg` for searching text reduce the time to finish a task? |
| Editing tools | Does [Hashline](https://stencil.so/blog/the-harness-problem), which checks a line’s content before editing it, reduce failed edits and repeated reads? |
| Skills and engineering methods | Does [Ponytail](https://ponytail.dev/) help the agent reuse the existing session check instead of building another one? |

Start with only the tools the task needs. Suppose the logs show that agents repeatedly search for a symbol, open several files and search again. Test a tool that returns the definition and its callers together. Keep it only if it improves verified delivery. Fewer calls alone do not prove that.

Repeat the comparison when a version changes. If a vendor bundles the model and harness, compare the complete systems. See [the proposed experiments and their sources](docs/research/agent-workflows.md#what-to-test-beyond-prompts).

### How to improve a prompt

Our [proposed trial](docs/gepa.md) uses **GEPA**, a tool that suggests prompt changes from examples and feedback. Given “The plan assumes a person opens the link first,” it might suggest “Identify which people or automated services can trigger each action.”

Test both prompts on new cases, such as a one-use invitation to join a team. Keep the model, harness, tools and checks the same. Repeat the comparison. If the results are inconclusive, keep the current prompt. The project owner decides whether to adopt a change.

## How will we know Agent Talk works?

We plan to **rebuild our current system with Agent Talk** and compare it with the original. Both versions must pass the same independent checks. We will count the time and cost of planning, failed attempts, review, corrections and verification.

Success means delivering the same required behavior **in less time and at lower total cost**, without weakening the checks. A rebuild has an advantage: we already know how the system works. To separate that advantage from the effect of Agent Talk, we will [compare the same features](docs/research/agent-workflows.md#the-rebuild-test) with and without it.

## What you can do today

The current Elixir application lets you:

- Define tasks, preview instructions and reuse prompts across projects.
- Activate a reviewed plan and retrieve its task order after a restart.
- [Run one approved task](docs/hub.md#run-one-planned-task) from a pinned Git snapshot.
- Submit a registered command to the local server with a reviewed prompt and record an independent assessment.
- Look up the prompt version, duration, command status and assessment later.
- [Trace one attempt](docs/instrumentation.md#trace-an-attempt) through its tool calls and review with OpenTelemetry.
- Close the client while a command runs. [Review the result in the browser](docs/hub.md#review-in-the-browser) or open a new terminal.

Keep the plan and review notes with the project. The hub (local server) keeps metadata by default. The project owner can [retain private answers, code changes and independent checks](docs/hub.md#retain-private-results) for a limited time. For Pi, it records usage, reported costs and observed turns and tools. It does not optimize prompts automatically.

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
