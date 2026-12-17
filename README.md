# Agent Talk

Agent Talk is a project management system for software development with AI coding agents. Our goal is to turn ideas into working software that meets agreed requirements.

## Why we are building Agent Talk

A coding agent can read code, make changes and run tests. A software project usually spans many conversations with agents.

When you return to a project, three questions matter:

- What did we agree to build?
- How do we know it works?
- What still needs attention?

You should not have to read old conversations to find the answers. We are building Agent Talk to keep the plan, decisions and test results together for each project.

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

Keep reusable instructions separate from the task. For example, “test both allowed and denied access” applies to many features. “Confirm the same link in two browsers” applies to this one.

Review the change and the test results. Ask an independent reviewer to check the behavior against the specification. You decide whether to accept the change.

### Deploy

Approve a specific version for release. After deployment, repeat the checks on the running application. For this example, send a link to a test account that uses an email scanner. Verify that the user can still sign in exactly once.

## How we improve the process

We want to measure time, cost and failures at each step, from planning through deployment.

Suppose one agent makes a change quickly but needs two corrections. Another takes longer and passes the same checks on the first attempt. Which approach costs less?

Compare the total cost of reaching a verified result. Include review and corrections. To test a different AI model, keep the task, instructions, tools and checks the same. Apply the same method to other changes.

## What you can do today

We are building Agent Talk in Elixir, based on our experience with coding agents. You can already:

- Define tasks and preview the instructions an agent would receive.
- Reuse the same instructions across projects.
- Track how long a command takes. Record the reviewer’s decision separately.
- Inspect usage and estimated cost when the Pi coding agent reports them.

Agent Talk does not yet run tasks directly from a plan. You choose when to start work, accept a change or deploy a release.

**[Follow the complete email sign-in example](WORKFLOW.md)** to see the specification, all seven tasks and the checks for a development release.

[Task definitions](docs/tasks.md#read-a-task-file) · [Reusable instructions](docs/prompts.md) · [Command reference](docs/hub.md#command-reference) · [Project status](docs/mvp-verification.md)
