# Agent Talk

Agent Talk turns a software requirement into small tasks for coding agents. Each task gets a fresh session and produces one result someone else can check.

**One person, one laptop.** Agent Talk is designed for 3–10 projects, typically 2–5 active at a time. These are working assumptions, not limits. Your tools already handle authentication. The [target design](docs/design.md#one-operator-one-laptop) adds no Agent Talk login or permission model. The [current hub](docs/hub.md) still uses API and review credentials.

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

[Browse enabled projects locally](docs/hub.md#browse-projects-locally) to see approved specifications, plans and blockers. [Browser planning](docs/implementation/p2-planning-workspace.md) currently works only in tests. Browser execution is [proposed](docs/implementation/05a-dashboard.md#page-map).

1. Write the specification and tasks in Git. [Preview a task locally](WORKFLOW.md#preview-a-task) without running a model.
2. Use the CLI to activate the plan, inspect the pinned inputs and [submit one approved task](docs/hub.md#run-one-planned-task). Enable [retention](docs/hub.md#retain-private-results) first if you need the result later.
3. Follow progress on the local dashboard. [Review approved results in the browser](docs/hub.md#review-in-the-browser), save independent checks and record one decision on a finished attempt.

The hub records **verified** or **failed** for an attempt. It does not store **UPDATE** or a specification review. A dependency passes references, not source changes. The owner integrates changes in Git, checks the combined revision and controls release. No automatic runs, retries, approvals or deployments.

[CLI reference](docs/hub.md) · [Prompts](docs/prompts.md) · [Server acceptance status](docs/mvp-verification.md) · [Telemetry](docs/instrumentation.md) · [Research](docs/research/agent-workflows.md) · [Proposed GEPA trial](docs/gepa.md)
