# Workflow: add email sign-in and deploy to dev

The example app can check sessions. It needs a sign-in flow and a protected account page.

![Plan: write the specification, split the work and review the plan. Build: implement and check one task at a time. Deploy: release the approved app to dev and check it.](docs/workflow.svg)

You choose when to continue. A **plan** is an ordered list of **tasks**. Each task has one result you can check in a fresh session. Each run is a separate **attempt**.

## Commands by step

Task files support preview only. Run `mix task.preview` in the Agent Talk checkout without a hub. For `"$AT"` commands, [start the hub and set the CLI path](docs/hub.md#run-the-hub-and-cli).

| Step | Command | What it does |
|---|---|---|
| 1. Specify | `"$AT" compose --text plan/create-spec` | Show the instructions for writing a specification. |
| 2. Plan | `"$AT" compose --text @plan` | Show the planner’s instructions. Give the agent the specification separately. |
| 3. Review | `"$AT" compose --text plan/verify-plan` | Show the checks for the plan reviewer. |
| 3–5. Inspect a task | [`mix task.preview`](docs/tasks.md#preview-one-task-now) | Validate all supplied files. Print one task with its prompt. |
| 4. Run a check | [`"$AT" track`](docs/hub.md#try-a-task-preview-without-a-model) | Run a local command without adding instructions. Save the attempt ID. |
| Any step with plain task text | [`"$AT" run`](docs/hub.md#try-a-prompt-without-a-model) | Add a reviewed prompt to the text. Send both to a local command. |
| After `track` or `run` | [`"$AT" show`](docs/hub.md#review-an-attempt) | Inspect one attempt by ID. Check the actual output separately. |
| After review | [`"$AT" assess`](docs/hub.md#review-an-attempt) | Record one decision for that attempt. This does not approve a release. |
| 5. Deploy | `"$AT" compose --text deploy/review-release-changes` | Preview the release review prompt. The operator uses the app’s procedure to deploy. |

See [CLI syntax and options](docs/hub.md#command-reference). For older plans only, use [`mix plan.preview`](docs/tasks.md#older-array-format). Catalog maintainers use [`mix prompts.hash`](docs/prompts.md#publish-a-prompt) to publish new instructions.

## Plan

Use the prompts from steps 1–3 in your planning session. `compose` does not call an agent or write files.

### 1. Write the specification

Read the app’s `AGENTS.md` and any rules for the files you will change. Check what already works.

Reuse the package in `~/code/datadeft/datadeft-auth/hex/`. Read the [integration notes](https://github.com/DataDeft/datadeft-auth/blob/4f1a4aa496aeba639a6a54feb9483a018131390b/hex/datadeft_auth/PLUG-INTEGRATION.md) and [browser example](https://github.com/DataDeft/datadeft-auth/blob/4f1a4aa496aeba639a6a54feb9483a018131390b/hex/examples/bandit_magic_link/README.md). The demo uses in-memory storage and a private mailbox. **Deploy the app, not the demo.**

Ask the agent to [write a specification](prompts/plan/0c31605669cb-create-spec.md):

> Users need access to their account by email. A mail scanner can open a link before the user does. Write the success and refusal cases. List open decisions. Do not change code.

Review this example with the owner:

| When | The app must |
|---|---|
| A visitor requests `/account` without a valid session | Show no account data. |
| A user opens `/account` with a valid session | Show only that user’s account. |
| A known user requests a link | Send a link to the test inbox. |
| An unknown user requests a link | Send nothing. Show the same response as for a known user. |
| A scanner opens the link | Leave the link usable. Create no session. |
| The user confirms sign-in | Create one session. Refuse a second confirmation of the same link. |
| The user signs out | Refuse the old cookie. Keep other sessions valid. |

Agree on the test inbox, session store and `dev` target. Exclude package changes and production access. Save the specification in `.agent-talk/specs/sign-in.md`.

### 2. Split the work into tasks

Give the [planner](prompts/plan/03305d06e5f4-create-plan.md) the specification, [project settings](examples/auth/project.json), [task schema](priv/schemas/task-v1.schema.json) and available [prompts](docs/prompts.md). `@plan` requests no tools. Supply the relevant source facts directly.

> Return one JSON object per task. Keep focused tests with each change. Name required earlier results in `depends_on`. Stop if an input is missing.

Each row links to one task file. [Read AUTH-4 field by field](docs/tasks.md#read-a-task-file) to see how one requirement becomes a task.

| Task | Result | Needs |
|---|---|---|
| [AUTH-1](examples/auth/AUTH-1.json) | Protect `/account`. | — |
| [AUTH-2](examples/auth/AUTH-2.json) | Request a sign-in link without revealing account membership. | — |
| [AUTH-3](examples/auth/AUTH-3.json) | Open the link without signing in. | AUTH-2 |
| [AUTH-4](examples/auth/AUTH-4.json) | Confirm once and open the protected page. | AUTH-1, AUTH-3 |
| [AUTH-5](examples/auth/AUTH-5.json) | Sign out and revoke the session. | AUTH-4 |
| [AUTH-6](examples/auth/AUTH-6.json) | Verify the full flow independently. | AUTH-5 |
| [DEV-1](examples/auth/DEV-1.json) | Report whether the candidate is ready for `dev`. | AUTH-6 |

### 3. Review the plan

From the Agent Talk checkout, validate the seven tasks and preview AUTH-4:

~~~sh
d=examples/auth
mix task.preview "$d/project.json" AUTH-4 \
  "$d/AUTH-1.json" "$d/AUTH-2.json" "$d/AUTH-3.json" "$d/AUTH-4.json" \
  "$d/AUTH-5.json" "$d/AUTH-6.json" "$d/DEV-1.json"
~~~

Look for `# Task AUTH-4 (app)`. The prompt comes first. The preview excludes the other tasks and their results.

Validation checks structure, not coverage. Ask a second agent to [review the plan](prompts/plan/fd8143e3df02-verify-plan.md) without editing it:

- Can you trace each specification row to a task and an independent check?
- Can AUTH-4 use the protected page and link flow without the planning chat?
- Does AUTH-6 test a second confirmation and the old cookie? A successful sign-in alone is insufficient.

Resolve gaps. Get approval for the specification, plan, settings and prompt versions. Commit the specification and `.agent-talk/tasks/<id>.json` files. Keep progress, approvals and attempt IDs out of Git.

## Build

### 4. Implement and check one task at a time

For AUTH-1 through AUTH-5:

1. Select one task. Check the source revision and each required earlier result. Dependency IDs do not supply code or evidence.
2. Start a fresh session. Supply the reviewed prompt and exact input revisions. Include project rules once. Put the task last.
3. Reproduce the gap. Make the change and run focused tests. Request the diff, test results and untested cases.
4. Check the result. For AUTH-1, try no cookie, an invalid cookie and a valid session. Inspect the response body and status.
5. Save the revision and evidence. Stop if a check fails or evidence is missing. Otherwise, choose the next task.

For example, [track a check](docs/hub.md#run-the-hub-and-cli) from the app checkout. This example assumes a registered `web` project, a `checks` profile and the test file shown.

~~~sh
"$AT" track web checks AUTH-1 -- mix test test/account_test.exs
~~~

Here `AUTH-1` labels the test run. It does not load `AUTH-1.json`. Use the attempt ID from stderr to [inspect and assess the check](docs/hub.md#review-an-attempt), not the coding session.

For AUTH-6, give an independent reviewer the candidate and specification. Use synthetic accounts. Record pass, fail or untested for each row. Omit links, cookies and credentials. Ask the owner to approve the exact revision before merge.

## Deploy

### 5. Release the approved app to dev

1. Repeat the step 3 preview with `DEV-1` instead of `AUTH-4`. Compare the candidate and live revisions. Check the evidence, recovery procedure and conditions for stopping.
2. Ask the release owner to approve the exact artifact for `dev`. A merge or a passing review does not grant release authority.
3. Follow the app’s release procedure as the authorized operator. Without that procedure or approval, stop at the readiness report.
4. Confirm the live revision. Repeat sign-in, link reuse and sign-out with a test account. Confirm that the old cookie no longer grants access.
5. Record the revision, target and results. If a check fails, stop and follow the approved recovery procedure. Do not retry an uncertain release.
