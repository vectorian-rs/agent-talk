# Agent Talk

**Agent Talk is a minimal, local orchestrator for one person working with coding agents.** It runs each task in a fresh session, records what happened and links the result to an independent assessment.

The goal is a [self-improving coding workflow](docs/design.md#how-the-workflow-improves). Use evidence from past attempts to improve the next task, prompt or tool choice. You decide what changes.

**One person, one trusted laptop.** Use your existing GitHub CLI and harness sign-ins. Agent Talk has no accounts, roles or project permissions. Keep the [hub](docs/hub.md) on loopback. Anyone who can reach it can inspect retained results and record assessments.

**Plan thoroughly. Build incrementally. Verify independently. Deploy explicitly.**

[Full workflow: files, processes and handoffs](docs/delivery.svg) · [Two task files](docs/tasks.md#read-a-task-file) · [Worked example](WORKFLOW.md) · [Six-step MVP roadmap](docs/implementation-plan.md#product-roadmap)

## Start with the hardest question

“Let me sign in with a one-use email link.” What counts as using it? A mail scanner may open the link before the user does. If opening it signs someone in, the real user gets a dead link.

**Decide before coding:** opening the link shows a form. Only confirmation starts a session. A second confirmation must fail. Inspect the repository, agree on the route and session behavior, then give each task the relevant decisions, inputs and checks. The next session should not have to design the feature again.

![Plan the work, build one result at a time, review each change and the integrated candidate, then seek separate release approval if needed.](docs/workflow.svg)

## One review, two questions

| Scope | What does an independent reviewer check? | Outcome |
|---|---|---|
| Task review (code review for a patch) | Does this exact result meet its task and domain criteria? | **UPDATE** with specific findings or **PASS** |
| Specification review | Does the integrated revision satisfy every required scenario? | **PASS** or **FAIL** with the unmet requirements |

A form and handler can each pass tests but disagree on the route. Test the real form through the proxy. Missing evidence leaves the review open. A pass never authorizes deployment.

## What goes where?

**Tasks are JSON, never TOML.** A project is a Git repository. This example shows two tasks from the [sign-in plan](WORKFLOW.md#2-split-the-work-into-tasks).

~~~text
agent-talk.toml                  Project identity only: project_id = "web"
.agent-talk/
  specs/sign-in.md               Specification: requirements and scenarios
  tasks/AUTH-1.json              One task: protect the account page
  tasks/AUTH-2.json              One task: request a sign-in link
~~~

The **execution plan** is the ordered list of tasks for a specification. The owner selects the Git commit, specification and task IDs in the [private server configuration](docs/hub.md#activate-a-reviewed-plan). No extra plan file is needed. The hub stores progress in SQLite, not in Git.

**Plan, Build and Deploy** describe what a task does, not its file format or permissions. [Project structure and categories](docs/design.md) · [Four contracts](docs/contracts.md) · [Repeat the design review](docs/design.md#repeat-the-design-review)

## What works today

[Browse registered projects](docs/hub.md#browse-projects-locally), inspect plans and blockers, or [draft and export a plan](docs/implementation/p2-planning-workspace.md). [Run a catalog prompt](docs/hub.md#run-a-prompt) from a project. Use the CLI for planned work.

1. Choose **Projects → project → Plan → New feature** to preview and run specification generation. Review the draft, generate tasks separately, then export and review the files in Git. Manual drafting still works. [Preview a task locally](WORKFLOW.md#preview-a-task) without running a model.
2. Use the CLI to activate the plan, inspect the pinned inputs and [submit one approved task](docs/hub.md#run-one-planned-task). Enable [retention](docs/hub.md#retain-private-results) first if you need the result later.
3. Follow progress on the local dashboard. [Review approved results in the browser](docs/hub.md#review-in-the-browser), save independent checks and record one decision on a finished attempt.

The hub records **verified** or **failed** for an attempt. It does not store **UPDATE** or a specification review. A dependency passes references, not source changes. The owner integrates changes in Git, checks the combined revision and controls release. No automatic runs, retries, approvals or deployments.

[CLI reference](docs/hub.md) · [Prompts](docs/prompts.md) · [Server acceptance status](docs/mvp-verification.md) · [Telemetry](docs/instrumentation.md) · [Research](docs/research/agent-workflows.md) · [Proposed GEPA trial](docs/gepa.md)
