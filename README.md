# Agent Talk

Agent Talk is a project management system for software development with AI coding agents. Our goal is to turn ideas into working software that meets agreed requirements.

## Why we are building Agent Talk

A coding agent can read code, make changes and run tests. A software project usually spans many conversations with agents.

When you return to a project, three questions matter:

- What did we agree to build?
- How do we know it works?
- What still needs attention?

You should not have to read old conversations to find the answers. We are building Agent Talk to connect each requirement to the work, the instructions and the reviewer’s decision.

That history lets us ask another question: **Which instructions should we improve before the next project?**

## An example: sign in by email

> Let me sign in with a link in my email. The link should work only once.

An agent builds the feature. You open the link, sign in and try the link again. The application refuses the second attempt. The test passes.

Some email services scan links for threats. If the scanner opens the link first, the user receives a link that no longer works.

The request left one question open: **What counts as using the link?**

We decide that opening the link should show a confirmation page. Only the user’s confirmation should sign them in.

## How we manage the work

### Plan

A **specification** records the behavior we expect. A **plan** divides the work into **tasks**. Each task has one result that a reviewer can check independently.

The distinction between opening a link and confirming sign-in gives us two tasks:

| Task | Expected result | How to check it |
|---|---|---|
| Open the link | Show the confirmation page. Keep the link usable. | Open the same link in two browsers. Neither browser should be signed in. |
| Confirm sign-in | Sign in exactly once. | Confirm in the first browser, then in the second. Only the first browser should have access. |

### Build

Choose one task and start a new conversation. Give the agent the project rules, the task and its checks.

We call the reusable instructions a **prompt**. For example, “test both allowed and denied access” applies to many features. Keep the specific check, “confirm the same link in two browsers,” in the task.

Review the change and the test results. Ask an independent reviewer to check the behavior against the specification. You decide whether to accept the change.

### Deploy

Approve a specific version for release. After deployment, repeat the checks on the running application. For this example, send a link to a test account that uses an email scanner. Verify that the user can still sign in exactly once.

## How Agent Talk connects prompts to results

Fixing the sign-in plan solves one problem. Improving the planning prompt could prevent the same mistake on other projects.

1. **Choose a prompt.** Review the reusable instructions for planning a feature.
2. **Run one task.** Agent Talk sends the prompt and your task to a local agent. For example: “Plan how to test a sign-in link that works only once.” Each run is a separate **attempt**.
3. **Keep a durable log.** Agent Talk records the prompt version, duration and command status. If the plan misses the scanner, record a failed review even if the command succeeded.

Next week, you can look up the attempt, recover the exact prompt and see the decision. Keep the plan and review notes with the project. The log does not contain the command output.

### From measurements to better instructions

Recording measurements during each attempt is **instrumentation**. **Observability** means we can use those records to understand what happened. Did a faster planning step lead to more corrections during review? We want to measure time, cost and failures from planning through deployment.

Our [proposed trial](docs/gepa.md) uses **GEPA**, a tool that suggests prompt changes based on examples and feedback.

1. **Propose a change.** Give GEPA approved examples and feedback: “The plan assumes a person opens the link first.” A new instruction might say: “Identify which people or automated services can trigger each action.”
2. **Test both prompts.** Use the same tasks, model, tools and checks. Include cases GEPA has not seen, such as a one-use invitation to join a team.
3. **Choose what to reuse.** Compare verified results and total cost, including failed attempts, reviews and corrections. Check what got worse. The project owner decides whether to use the new prompt next time.

## What you can do today

We are building Agent Talk in Elixir, based on our experience with coding agents. You can already:

- Define tasks and preview the instructions an agent would receive.
- Reuse the same instructions across projects.
- Run a local command with a reviewed prompt. Look up the attempt and record a reviewer’s decision.
- Inspect usage and estimated cost when the Pi coding agent reports them.

Agent Talk does not yet run tasks directly from a plan or optimize prompts with GEPA. You choose when to start work, change a prompt, accept a change or deploy a release.

**[Follow the complete email sign-in example](WORKFLOW.md)** to see the specification, all seven tasks and the checks for a development release.

[Task definitions](docs/tasks.md#read-a-task-file) · [Reusable instructions](docs/prompts.md) · [Command reference](docs/hub.md#command-reference) · [Project status](docs/mvp-verification.md)
