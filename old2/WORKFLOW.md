# Workflow: add email sign-in and deploy to dev

A user wants to sign in by email and see their account. The app can already tell whether a user is signed in. It needs a way to send sign-in links and protect the account page.

Follow the feature from the first request to a release in `dev`, the development environment. You decide when to continue. See [commands by step](#commands-by-step) when you need the exact syntax.

The project is the `web` repository. [Categories](docs/design.md#task-categories) describe intent, not extra v1 fields. A prompt supplies instructions, not authority.

[Full workflow with file types and handoffs](docs/delivery.svg) · [Where the files live](docs/tasks.md#where-files-live) · [Product roadmap](docs/implementation-plan.md#product-roadmap)

## Plan · specification

### 1. Write the specification

Plan directly from the project, before activating any tasks in the hub. **Input:** the owner’s request and existing account behavior. **Output:** a reviewed specification. No execution plan is required yet.

A **specification** describes what users must be able to do and what the app must prevent. Read the project rules in `AGENTS.md`. Check what already works.

This example uses the DataDeft authentication package in `~/code/datadeft/datadeft-auth/hex/`. Read the [integration notes](https://github.com/DataDeft/datadeft-auth/blob/4f1a4aa496aeba639a6a54feb9483a018131390b/hex/datadeft_auth/PLUG-INTEGRATION.md) and [browser example](https://github.com/DataDeft/datadeft-auth/blob/4f1a4aa496aeba639a6a54feb9483a018131390b/hex/examples/bandit_magic_link/README.md). The demo uses in-memory storage and a private mailbox. **Deploy the app, not the demo.**

Ask the agent to [write a specification](prompts/plan/0c31605669cb-create-spec.md):

> Users need access to their account by email. A mail scanner can open a link before the user does. Write the success and refusal cases. List open decisions. Do not change code.

Review these rules with the project owner. R1 and R2 link to the [specification excerpt](docs/contracts.md#project-and-specification). A **session** tells the app which user signed in. The browser sends a cookie to identify that session.

| When | The app must |
|---|---|
| A visitor requests `/account` without a valid session | Show no account data. |
| A user opens `/account` with a valid session | Show only that user’s account. |
| A known user requests a link | Send a link to the test inbox. |
| An unknown user requests a link | Send nothing. Show the same response as for a known user. |
| R1. A scanner opens the link | Leave the link usable. Create no session. |
| R2. The user confirms sign-in | Create one session. Refuse a second confirmation of the same link. |
| The user signs out | Refuse the old cookie. Keep other sessions valid. |

Agree on the test inbox, session store and `dev` target. Exclude package changes and production access. Save the specification in `.agent-talk/specs/sign-in.md`.

## Plan · execution plan

### 2. Split the work into tasks

Explore the account route, session store and authentication package. Decide interfaces, costs and checks now, not in seven separate sessions.

The **execution plan** orders tasks by dependency. Each task produces one checkable result. For example, AUTH-4 needs the protected page from AUTH-1 and the form from AUTH-3.

**This is a plan, not a runnable chain.** Each run starts from the same pinned source. A dependency supplies references, not edits. If AUTH-4 needs code missing from that source, [integrate the reviewed changes](#integrate-and-review-against-the-specification) and plan the remaining work against the new commit. Progress does not transfer.

| Task | Result | Needs |
|---|---|---|
| [AUTH-1](examples/auth/AUTH-1.json) | Protect `/account`. | — |
| [AUTH-2](examples/auth/AUTH-2.json) | Request a sign-in link without revealing account membership. | — |
| [AUTH-3](examples/auth/AUTH-3.json) | R1. Open the link without signing in. | AUTH-2 |
| [AUTH-4](examples/auth/AUTH-4.json) | R2. Confirm once and open the protected page. | AUTH-1, AUTH-3 |
| [AUTH-5](examples/auth/AUTH-5.json) | Sign out and revoke the session. | AUTH-4 |
| [AUTH-6](examples/auth/AUTH-6.json) | Verify the full flow independently. | AUTH-5 |
| [DEV-1](examples/auth/DEV-1.json) | Report whether the new version is ready for `dev`. | AUTH-6 |

All seven are **Build** tasks. AUTH-6 and DEV-1 produce reports, not live changes. [Inspect two task files](docs/tasks.md#read-a-task-file).

To create a similar plan, give the [planning agent](prompts/plan/03305d06e5f4-create-plan.md) the specification and relevant facts about the code. Include the [project settings](examples/auth/project.json), [rules for task files](priv/schemas/task-v1.schema.json) and available [prompts](docs/prompts.md). The planning prompt `@plan` tells the agent not to use tools.

> Write one JSON file per task. Name exact inputs, files, interfaces, constraints, deliverable and focused test commands with expected results. Include a simplification pass and domain review. List dependencies in `depends_on`. Stop if an input is missing.

See [the decisions behind AUTH-4](docs/contracts.md#decisions-made-during-planning), including the POST route and atomic session creation.

### 3. Review the execution plan

A file can be valid and still describe the wrong work. Ask a second agent to [review the plan](prompts/plan/fd8143e3df02-verify-plan.md) without editing it:

- Can you trace each specification row to a task and an independent check?
- Can AUTH-4 use the protected page and link flow without the planning chat?
- Does AUTH-6 test a second confirmation and the old cookie? A successful sign-in alone is insufficient.

A **preview** shows the instructions for one task without calling an agent. [Preview AUTH-1, then AUTH-4](#preview-a-task). Check that each task makes sense without the planning conversation.

Resolve gaps. Get approval for the specification, plan, settings and prompt versions. Commit the specification and `.agent-talk/tasks/<id>.json` files. Keep progress, approvals and execution history out of Git.

## Build · one result at a time

### 4. Implement and check one task at a time

Select one Build task. Before running it, [choose which files to retain](docs/hub.md#retain-private-results). The hub deletes its temporary checkout.

1. **Check the inputs.** Inspect the pinned source and earlier results. Stop if a required input is missing.
2. **Implement and test.** Use a fresh session for one task. Reproduce the gap, make the smallest complete change and run the prescribed checks. Return unresolved decisions to Plan.
3. **Simplify.** Remove duplication and unnecessary complexity in the change. Leave clear code alone. Preserve behavior and rerun the focused checks after edits.
4. **Review the exact result independently.** Check the task criteria and relevant risks below. [Record the observations](docs/hub.md#record-independent-checks). **UPDATE** names what to correct. **PASS** accepts this result only. With insufficient evidence, leave the review open. If the result changes, review the new version.

| Review | What to check |
|---|---|
| Backend | Exercise access with missing, invalid and valid cookies. Race two confirmations. Verify one session and no token exposure. |
| Frontend | Follow the actual form action, method and CSRF fields. Check focus, keyboard submission and refusal messages. |
| Infrastructure | Inspect the proposed resource changes, target, permissions, cost and recovery path. Do not apply them during review. |

For example, if AUTH-1 exposes another user's account, request **UPDATE** with the failing case. The hub calls a demonstrated failure `failed`, not `UPDATE`. Only an explicit new attempt can produce a corrected result. Keep the original decision. A [registered test run](#record-a-test-run) is not the coding attempt.

### Integrate and review against the specification

1. **Recover the change.** The hub captures named files, not a complete diff. In a separate checkout at the pinned commit, reconstruct the reviewed files, including modes and deletions. Inspect the diff, including new files.
2. **Integrate explicitly.** Combine passing changes in Git. Review conflict resolutions and any changed results again. Pin the resulting candidate.
3. **Check the whole feature.** For AUTH-6, give an independent reviewer that revision and the full specification. Use test accounts. Record expected and observed behavior for every row, including scanner visits, reuse and old cookies. Omit links, cookies and credentials.
4. **Record the [specification review](docs/contracts.md#specification-review).** **FAIL** names unmet requirements. Return missing decisions to Plan or defects to Build. **PASS** requires the integrated candidate to satisfy every scenario. Keep the report with release evidence. A correct report can describe a failed candidate. Ask the owner to approve the exact passing revision before merge.

## Deploy · a separate authorized change

### 5. Release the approved app to dev

Stop unless the integrated candidate passed and the owner wants a release. The rollout happens outside the hub.

1. [Preview the release review](#preview-a-task) by selecting `DEV-1` instead of `AUTH-4`. Compare the proposed version with the running version. Check the evidence, recovery procedure and conditions for stopping.
2. Ask the release owner to approve the exact build for `dev`. A merge or a passing review does not grant release authority.
3. Follow the app’s release procedure as the authorized operator. Without that procedure or approval, stop at the readiness report.
4. Confirm the live revision. Repeat sign-in, link reuse and sign-out with a test account. Confirm that the old cookie no longer grants access.
5. Record the revision, target and results. Review the live deployment independently of the earlier readiness report. If a check fails, stop and follow the approved recovery procedure. Do not retry an uncertain release.

## Commands by step

Run `mix task.preview` from the Agent Talk directory. It only previews task files.

The **hub** is a local service that runs registered commands and provides prompts. [Start the hub and set `AT` to the command-line client’s path](docs/hub.md#run-the-hub-and-cli). Commands that start with `"$AT"` use the hub. `compose` only prints instructions. It does not call an agent or write files.

| Step | Command | What it does |
|---|---|---|
| 1. Specify | `"$AT" compose --text plan/create-spec` | Show the instructions for writing a specification. |
| 2. Prepare tasks | `"$AT" compose --text @plan` | Show the planner’s instructions. Give the agent the specification separately. |
| 3. Review | `"$AT" compose --text plan/verify-plan` | Show the checks for the plan reviewer. |
| 3–5. Inspect a task | [`mix task.preview`](#preview-a-task) | Validate all supplied files. Print one task with its prompt. |
| 3. Activate | [`activate` and `status`](docs/hub.md#activate-a-reviewed-plan) | Save the reviewed order and recover progress. |
| 4. Execute | [`preview` and `run-task`](docs/hub.md#run-one-planned-task) | Inspect one task and submit it after approval. |
| 4. Run a check | [`"$AT" track`](docs/hub.md#run-the-hub-and-cli) | Run a registered command without adding instructions. Save the attempt ID. |
| Any step with plain task text | [`"$AT" run`](docs/hub.md#try-a-prompt-without-a-model) | Add a reviewed prompt to the text. Send both to a registered command. |
| After `track`, `run` or `run-task` | [`"$AT" show`](docs/hub.md#review-an-attempt) | Inspect one attempt by ID. Check the actual output separately. |
| Before a decision | [`"$AT" evidence`](docs/hub.md#record-independent-checks) | Save independent check results if the owner enabled retention. |
| After review | [`"$AT" assess`](docs/hub.md#review-an-attempt) | Record one decision for that attempt. This does not approve a release. |
| Before Deploy · check readiness | `"$AT" compose --text deploy/review-release-changes` | Preview the release review prompt. The operator uses the app’s procedure to deploy. |

See [contracts and artifacts](docs/contracts.md) and [CLI syntax and options](docs/hub.md#command-reference). For older plans only, use [`mix plan.preview`](docs/tasks.md#older-array-format). Catalog maintainers use [`mix prompts.hash`](docs/prompts.md#publish-a-prompt) to publish new instructions.

### Preview a task

Start with AUTH-1. It protects the account page. The [project settings](examples/auth/project.json) list the parts of the project. The [task file](examples/auth/AUTH-1.json) names the part to change (`app`), the prompt and the checks.

From the Agent Talk directory, run:

~~~sh
mix task.preview examples/auth/project.json AUTH-1 examples/auth/AUTH-1.json
~~~

| Part of the command | Meaning |
|---|---|
| `mix task.preview` | `mix` runs project commands. `task.preview` checks the files and prints one task with its prompt. |
| `examples/auth/project.json` | Use the settings for the example project. |
| `AUTH-1` | Select the task with this identifier (ID). |
| `examples/auth/AUTH-1.json` | Read the task definition from this file. |

Look for `# Task AUTH-1 (app)`. **Acceptance** states what must happen. **Check** tells you how to test it. Does the task cover both allowed and denied access?

The command needs both an ID and a file name because you can supply several files and select one task.

Now check all seven files and preview AUTH-4. Supply the files in plan order. Here `d` stands for the example directory.

~~~sh
d=examples/auth
mix task.preview "$d/project.json" AUTH-4 \
  "$d/AUTH-1.json" "$d/AUTH-2.json" "$d/AUTH-3.json" "$d/AUTH-4.json" \
  "$d/AUTH-5.json" "$d/AUTH-6.json" "$d/DEV-1.json"
~~~

Look for `# Task AUTH-4 (app)`. The prompt comes first. The preview excludes the other tasks and their results.

### Record a test run

This example assumes the owner registered `mix test test/account_test.exs` as the `checks` profile for project `web`.

~~~sh
"$AT" track web checks AUTH-1 --request-id account-check-1
~~~

Here `AUTH-1` labels the test run. It does not load `AUTH-1.json`. Use the attempt ID from stdout to [review the check](docs/hub.md#review-an-attempt), not the coding session.
