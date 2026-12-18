# Run registered commands

The hub is the local server. It runs one registered command at a time. See [commands by workflow step](../WORKFLOW.md#commands-by-step).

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
agent-talk assess ATTEMPT verified|failed [--output DIGEST --evidence DIGEST]
~~~

- `compose` previews [instructions](prompts.md#profiles) as JSON or readable text. It creates no attempt.
- `track` submits a registered check with empty stdin. `run` adds the reviewed prompt and a Task heading to plain UTF-8 text (1–65,536 bytes, not blank). The hub adds a final newline if needed. Do not send a complete task preview.
- Both print the attempt ID on acceptance (HTTP 202). You can close the terminal. A zero CLI exit means acceptance, not completion. The server rejects command, directory and environment overrides.
- `cancel` requests a stop for one active attempt ID. Success prints nothing. Use `show` to check the result. If the command finishes first, its result stands. A deadline stops the same process group.
- `show` retrieves the state, timing, exit, prompt manifest and assessment as JSON. `assess` records one decision after completion. Success prints nothing.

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

Both pages are read-only and available to local users without a credential. They work without JavaScript or internet access. Use the authenticated CLI for individual attempt details and actions.

## Activate a reviewed plan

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

The result is an attempt ID. The worker runs in a temporary copy of the pinned tree without Git history or task definitions. It deletes the copy on normal cleanup. Changes do **not** go back to your checkout. Use a command with an independently reviewable external result. The hub does not retain files or answers.

After independent checks, `assess ATTEMPT verified --output DIGEST --evidence DIGEST` records two lowercase SHA-256 references to the external result and evidence. The owner verifies the actual content. To use this result in AUTH-4, explicitly select both verified attempts in the project registration:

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

Paste the value after `Digest:`. The pin covers the prompt, not private task text. The registered command reads stdin. The hub discards raw output. Inspect `diagnostics` in `show` for stderr counts and error hints.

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

Compare the actual effects with acceptance criteria. A successful cat command cannot prove that sign-in works. Record `verified` only for independently checked results.

~~~sh
"$AT" assess "$id" verified
~~~

Use `failed` instead for a demonstrated failure. Leave missing evidence unassessed. Each completed attempt accepts one decision.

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
