# Run registered commands

The hub is the local server. It runs one registered command at a time. For planned work it records [attempts, artifacts and review decisions](contracts.md#attempt) separately. See [commands by workflow step](../WORKFLOW.md#commands-by-step).

**Current implementation:** The API credential and Review sign-in described below are still required by the existing hub. The [single-operator design](design.md#one-operator-one-laptop) relies on tools’ existing authentication instead. This guide describes what works today.

## Command reference

In the examples, [`"$AT"`](#run-the-hub-and-cli) points to `bin/agent-talk`. Brackets mark optional arguments.

~~~text
agent-talk compose [--text] ACTIVITY|@PROFILE [PART...]
agent-talk track PROJECT PROFILE TASK --request-id ID
agent-talk run PROJECT PROFILE TASK ACTIVITY|@PROFILE [PART...] --pin DIGEST --request-id ID < task.md
agent-talk activate
agent-talk status
agent-talk preview TASK
agent-talk run-task TASK --prompt-pin DIGEST --task-pin PIN --request-id ID
agent-talk cancel ATTEMPT
agent-talk show ATTEMPT
agent-talk review
agent-talk evidence ATTEMPT < checks.txt
agent-talk assess ATTEMPT verified|failed [--output REF --evidence REF]
~~~

- `compose` previews [instructions](prompts.md#profiles) as JSON or readable text. It creates no attempt.
- `track` submits a registered check with empty stdin. `run` adds the reviewed prompt and a Task heading to plain UTF-8 text (1–65,536 bytes, not blank). The hub adds a final newline if needed. Do not send a complete task preview.
- Both print the attempt ID on acceptance (HTTP 202). You can close the terminal. A zero CLI exit means acceptance, not completion. The server rejects command, directory and environment overrides.
- `cancel` requests a stop for one active attempt ID. Success prints nothing. Use `show` to check the result. If the command finishes first, its result stands. A deadline stops the same process group.
- `review` requests a one-time [browser review](#review-in-the-browser) code through authenticated `POST /review-code`.
- `show` retrieves the state, timing, exit, prompt manifest and assessment as JSON. It also returns [approved private results](#retain-private-results). `evidence` saves independent checks before assessment. `assess` records one decision after completion. Success prints nothing.

PROJECT selects a registration. PROFILE selects its command. For `run` and `track`, TASK is a label, not a file lookup. Use 1–40 ASCII letters, digits, underscores or hyphens per label and request ID. Use a unique request ID across the hub. If the response is lost, repeat the identical submission with the **same ID**. Changed requests and unrelated work while busy return HTTP 409. A deliberate new attempt needs a new request ID. Credential rotation invalidates request fingerprints and task approval pins. Check history before retrying. Preview planned tasks again and have the owner review the new pins.

## Start the hub

One hub tracks attempts across projects. Register each project once. Use its ID and execution profile to record work.

### Register two example projects

The example registers two projects. Use `p1` to track a successful command and `p2` to track a failure.

From the Agent Talk checkout, run the [example script](../examples/register-projects.sh) once with shell tracing off. It creates two project directories and a private configuration at `~/.config/agent-talk/config.json`. It refuses to overwrite an existing file.

~~~sh
sh examples/register-projects.sh
~~~

- Keep the configuration outside Git worktrees. Use absolute paths without symlinks.
- Keep the directory private (0700) and the file owner-only (0600).
- For a different location, set `AGENT_TALK_CONFIG` to the same absolute **path** in both terminals.
- Never put the token in an environment variable or an argument.

The hub and CLI compare the owner of the file and directory with the process's effective user ID. They read this ID directly from the operating system, not from an environment variable or an external command.

Restart the hub after editing the configuration or rotating the token. Trust the local listener before starting the CLI: it sends a bearer token over loopback HTTP.

Profiles require an absolute executable, fixed string arguments and a timeout of 1–86,400,000 ms. Optional `env` lists permitted variable names (default none). Names starting with `AGENT_TALK_`, `HONEYCOMB_` or `OTEL_` are reserved. `retention_days` defaults to 0 for metadata only (maximum 365). Targets and tools select prompt guidance, not permissions.

Register only trusted foreground commands. They run with the hub user's permissions in the registered directory, with only the listed environment variables. Do not register interpreters that execute arbitrary stdin. A profile is not a sandbox.

### Run the hub and CLI

In the Agent Talk checkout, start the hub:

~~~sh
mix run --no-halt
~~~

Open [the dashboard](http://127.0.0.1:4737/). Keep the hub running.
In a second terminal, set the absolute client path from the same checkout. Use it from any project directory.

~~~sh
AT="$PWD/bin/agent-talk"
id=$("$AT" track p1 a1 t1 --request-id example-1)
"$AT" show "$id"
~~~

After the first attempt finishes, submit `"$AT" track p2 a2 t2 --request-id example-2`. The CLI returns an attempt ID on acceptance. Once it finishes, `show` reports `"exit": 1` for that attempt. Neither needs a model.

## Inspect activity in the browser

[Overview](http://127.0.0.1:4737/) shows active work, the five newest attempts and all-time totals. The results table groups attempts by project, profile, stage and prompt digest. Mean duration excludes attempts that did not finish. An exit of 0 is not a verification decision.

[Attempts](http://127.0.0.1:4737/runs) shows up to 100 attempts per page, newest first. Enter an exact project ID, choose a state or combine both. Bookmark the resulting URL, for example [finished attempts for p1](http://127.0.0.1:4737/runs?project=p1&state=finished). Use **Refresh** to read the latest state. Times are UTC. A dash means no value was recorded.

Both pages are read-only and available to local users without a credential. They work without JavaScript or internet access. Use the CLI to start or cancel work. Open **Review** for private results. [Project browsing](#browse-projects-locally) requires a separate opt-in per registration.

### Review in the browser

1. Enable [retention](#retain-private-results) before running the task. For code, select output, changes, the paths to inspect and evidence. The hub cannot recover deleted snapshots.
2. Run `agent-talk review` in a private terminal. Paste the one-time code into [Review](http://127.0.0.1:4737/review) within two minutes. Never enter the API credential. Issuing another code invalidates the previous code and session.
3. Select an attempt. Read the answer and changed files. Compare the resulting text with the displayed source commit. A deletion is explicit. Unlisted paths were not captured. The hub does not apply changes or run checks for you.
4. Check the exact result independently. If evidence retention is enabled, save your observations once, without secrets. For a prerequisite, select the reviewed result to link it to these checks. Use the [CLI](#record-independent-checks) for external references.
5. Choose **Verified** or **Failed** and record the decision once. Leave the decision open if you lack evidence. It does not approve or start anything. Sign out when finished.

Review grants access to approved results and assessment across the hub for 15 minutes or until sign-out or restart. Use a trusted local browser and host: HTTP cookies are not isolated by port. Do not share the code, session or screen. Task bodies and stdin remain CLI/API-only. Both review and the public dashboard work without scripts.

## Browse projects locally

In the private server configuration, add `"local_browsing": true` inside each project registration you want to share. Restart the hub and open [Projects](http://127.0.0.1:4737/projects). No sign-in or cookie is needed. Remove the field or set it to `false` and restart to disable sharing. The default is off.

**Anyone who can reach the loopback listener can read enabled projects.** Use this only on a trusted development machine. Do not forward the port. This setting grants no access to private Review pages, draft authoring, API operations or execution controls. The [planning workspace](implementation/p2-planning-workspace.md) currently works only in tests.

Select a registration in **Projects**. A project can have no active plan. Otherwise check the pinned Git commit and plan revision. The page shows the specification as text, including decisions recorded there, plus task targets, order and dependencies. Keep secrets and private instructions out of approved specifications. Private task descriptions are not a source of browser-visible decisions.

An exit code describes execution. Only independent verification counts toward progress. A verified result still needs a server-selected binding with available result and evidence references. References do not integrate code or authorize a run. Refresh to see changes. If the registration and active revision disagree, the page withholds the combined view. Ask the owner to check the pinned definitions; browsing never activates a plan.

## Activate a reviewed plan

The owner selects the [execution plan](contracts.md#execution-plan-and-tasks) in the private `plan` field. Drafting tasks does not activate them. No separate plan file is needed.

Commit `agent-talk.toml` at the Git worktree root with only `project_id = "web"`. Use the ID of the registered checkout. Commit the specification as `.agent-talk/specs/sign-in.md` and reviewed [task files](tasks.md#read-a-task-file) under `.agent-talk/tasks/`. Register the target `app` for the sign-in example.

The owner adds this `plan` field to the **private server registration** for `web`, substituting the full reviewed Git commit. Restart the server to load the settings. This does not activate anything.

~~~json
"plan": {"commit":"FULL_COMMIT", "spec":"sign-in", "tasks":["AUTH-1","AUTH-2","AUTH-3","AUTH-4"]}
~~~

From that checkout or a subdirectory:

~~~sh
"$AT" activate
"$AT" status
~~~

`activate` checks the pinned project ID, specification, listed tasks in order and their declared context files. It ignores unrelated files and working copies. Preview and execution still check the entire snapshot. Each definition and the specification must be a regular file of at most 64 KiB. List 1–100 tasks. Activation returns the active revision and task order. Repeating the same activation keeps progress. While any attempt runs, activation returns HTTP 409, even for the same plan. Replacing the plan starts a new revision without deleting history. A rejected activation leaves the current plan intact.

`status` reads the active plan, dependencies and attempts from SQLite through the API. Before activation it returns `{"plan":null}`. Neither command starts work. Do not write progress files in the repository.

## Run one planned task

A [category](design.md#task-categories) describes purpose. A profile and its approved pins govern execution. A `deploy/` prompt cannot authorize a rollout.

A planned profile is a registered command with an extra `task` field. For example, the following field declares which requests the command can serve. The owner must configure the executable and arguments to enforce exactly these capabilities. This is not a sandbox. Never give the command access to approvals, credentials or deployment. Do not register an equivalent unrestricted command.

~~~json
"task": {"harness":"pi","version":"reviewed-1","model":"coding","tools":["read","edit","write","bash"],"target":"app"}
~~~

For Pi, include the [Pi profile fields](#observe-a-pi-session) below. For other harnesses, use a trusted fresh-session wrapper with automatic instruction discovery disabled. Exactly one profile must match. Only `run-task` can use it. Restart after private configuration changes.

~~~sh
"$AT" preview AUTH-1
~~~

Inspect the private JSON: target, permissions, resolved references, exact input, prompt manifest and pins. The prompt pin identifies public instructions. The task pin also covers the reviewed commit, settings, dependencies, execution profile and input. The server includes the specification and applicable `AGENTS.md` files (root, then directories containing context paths) before the final task. It rejects missing context, symlinks, submodules, trees over 64 MiB or input over 64 KiB.

If the owner approves **this execution**, add a project field `"approvals":{"AUTH-1":{"id":"review-1","pin":"TASK_PIN"}}` with the reviewed task pin. This authorizes explicit submissions for that pin until removed. It does not authorize release. Restart, then submit with the two values from preview:

~~~sh
"$AT" run-task AUTH-1 --prompt-pin PROMPT_PIN --task-pin TASK_PIN --request-id account-1
~~~

The result is an attempt ID. The worker runs in a temporary copy of the pinned tree without Git history or task definitions. It deletes the copy on normal cleanup. Changes do **not** go back to your checkout. Before submission, [enable retention](#retain-private-results) or arrange to save results outside the hub.

After [independent checks](#record-independent-checks), record the decision with references to both the result and the evidence. To use this result in AUTH-4, explicitly select both verified attempts in the project registration:

~~~json
"bindings":{"AUTH-4":{"AUTH-1":"ATTEMPT_ID_1","AUTH-3":"ATTEMPT_ID_3"}}
~~~

Use 32-character attempt IDs from the active revision. Preview AUTH-4 and review its own pins. Nothing chooses a retry, transfers artifacts or starts another task.

## Try a task preview without a model

[Preview AUTH-1](../WORKFLOW.md#preview-a-task) locally. This checks the definition and prints the prompt without submitting work.

## Try a prompt without a model

`@plan` selects reusable instructions. `a1` identifies a registered execution profile. Neither grants permissions.

Preview the instructions, tool policy and digest for a planning task:

~~~sh
"$AT" compose --text @plan
~~~

Paste the value after `Digest:`. The pin covers the prompt, not private task text. The registered command reads stdin. The example profile discards stdout. Inspect `diagnostics` in `show` for stderr counts and error hints.

~~~sh
printf 'Reviewed digest: '
read -r pin
printf '%s\n' 'Plan a check that a sign-in link works only once.' | "$AT" run p1 a1 t3 @plan --pin "${pin:?}" --request-id example-3
~~~

## Review an attempt

Copy the 32-character attempt ID from stdout. `exit` and `elapsed_ms` are `null` until the hub records completion. `outcome` stays `null` until assessment.

~~~sh
printf 'Attempt ID: '
read -r id
"$AT" show "${id:?}"
~~~

Compare the actual effects with acceptance criteria. A successful cat command cannot prove that sign-in works. Record `verified` only for independently checked results. For a standalone attempt:

~~~sh
"$AT" assess "$id" verified
~~~

Use `failed` for a demonstrated failure. Leave the decision open if evidence is missing. Each finished attempt accepts one decision. The [task review](design.md#one-review-two-scopes) can request an update in its findings, but `UPDATE` is not a CLI outcome. A correction requires a new attempt.

## Retain private results

By default, the hub keeps metadata only. To review a result after the snapshot is gone, the owner must select what to keep **before submission**. Add these fields to the private planned profile for AUTH-1, using the actual project paths:

~~~json
"retain": ["output", "changes", "evidence"],
"change_paths": ["lib/account.ex", "test/account_test.exs"],
"retention_days": 7
~~~

Restart the hub. Preview the task again and review its new pin. For an answer only, use `"retain": ["output"]` and set `retention_days`. Do not include `change_paths` in that case.

| Kind | What the hub can keep |
|---|---|
| `task` | Task text from `run` or the selected task as JSON from `run-task`. A tracked command has no task body. |
| `stdin` | Exact input prepared for the command, including instructions. This is not a record of what the model saw. |
| `output` | Plain stdout or the final text of a complete Pi reply. Add `"report": "v1"` to require a [structured report](contracts.md#artifacts). |
| `changes` | Planned tasks only. A JSON list of changed paths with new text and executable flag, or `file: null` for deletion. Compare with the pinned commit. |
| `evidence` | Independent check results submitted once by the reviewer, not the agent's report. |

Select at most 16 distinct relative file paths, each up to 256 bytes. Use letters, digits, underscores, hyphens and non-leading dots in each component. The hub rejects links and unsupported files. An empty change list means **no changes at those paths**. It says nothing about other files.

Use authenticated `show` (`GET /attempts/{id}`). An available entry in `artifacts` includes `content`, byte count, expiry in Unix seconds and a `local:KIND:PIN` reference. An absent kind or `not_retained` means retention was not enabled or is no longer permitted. `incomplete` means no usable result yet, failed capture or failed validation. `missing` means a recorded file is gone. `expired` means its time has elapsed. Do not interpret these states as an empty result.

Keep the response private. Do not select content that can include secrets. The hub does not redact arbitrary text. It keeps UTF-8 without NUL, up to 64 KiB per artifact. It reserves up to 1,024 slots per database, one per selected kind. If the full request does not fit, the command still runs without capture. Missing evidence does not justify verification.

Files are owner-only beside the private configuration, outside Git. Keep that directory with the database. Expiry starts at admission (1–365 days). The hub refuses expired reads immediately and attempts deletion at startup and once a minute, up to 100 files per pass. It checks current permission and a project-keyed fingerprint on each read. Rotating the credential invalidates local references. Use external storage for results that must outlast these limits.

### Record independent checks

Review the exact candidate. For AUTH-1, check account access with no cookie, an invalid cookie and a valid session. Save the observations without credentials in `checks.txt`. Use the [attempt ID](#review-an-attempt) in `id`. Wait for `finished`. Inspect the result, then upload the checks before assessment:

~~~sh
"$AT" show "$id"
"$AT" evidence "$id" < checks.txt
~~~

`evidence` sends `{"id":"ATTEMPT","content":"..."}` to `POST /evidence`. It returns a JSON `reference`. It does not record a decision. If all required checks passed, enter the complete `changes` reference from `show` and the evidence reference:

~~~sh
printf 'Output reference: '
read -r output
printf 'Evidence reference: '
read -r evidence
"$AT" assess "$id" verified --output "$output" --evidence "$evidence"
~~~

For an answer rather than a code change, use its `output` reference. Either reference can instead be the lowercase SHA-256 digest of an independently stored result. The reviewer must check external content. The hub cannot verify its availability or the reviewer's independence.

A verified task that supplies another task in its original plan needs both references. Without them the hub returns HTTP 422 and leaves the decision open. A malformed or partial pair is invalid. The hub checks local references against that attempt at assessment, dependent preview and submission. Expiry prevents a new handoff but does not erase the decision.

## Observe a Pi session

Use a separate profile with a trusted Pi executable, `args: []` and the following private field. Replace the example names with approved values. For planned work the version and ordered tool list must match the `task` policy. Its model alias selects this profile, not a provider directly.

~~~json
"pi": {"version":"reviewed-1","provider":"example","model":"approved-model","tools":["read","edit","write","bash"]}
~~~

Use `run-task` with the reviewed plan, or `run` for a separate, unplanned profile. Do not grant the latter equivalent authority. Use an empty tool list for planning from supplied facts. The server selects print mode, JSONL, a fresh ephemeral session and only the listed tools. It disables automatic extension, skill, template and instruction discovery. Keep credentials and isolation under operator control. Obtain explicit model and budget approval before live use.

Inspect `pi` in `show` for [measurements](instrumentation.md#what-the-hub-records-today). Incomplete measurements do not change the child exit or verify the task.

The hub supervises the command group with erlexec. A separate Rust reader drains each observed stream through a private named pipe. See [reader limits and measurements](instrumentation.md#reader-measurement).

## Current limits

- Use trusted foreground commands. They inherit your permissions. Prompt instructions cannot enforce tool restrictions.
- An interrupted attempt does not free capacity until erlexec confirms that the process group is empty. During cleanup, new requests return HTTP 409. An identical request still returns the original attempt ID.
- If cleanup times out or the group owner dies, the hub refuses new work. Check for surviving processes and stop them before restarting the hub. A full hub restart cannot confirm cleanup from the previous runtime.
- Local users can see dashboard summaries, not task labels or API details. Use opaque labels.
- SQLite stores metadata in `data/attempts.sqlite3`, not task text or command output. Optional [OpenTelemetry traces](instrumentation.md#trace-an-attempt) go to a trusted local collector. Export is off by default.
