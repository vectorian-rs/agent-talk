# Run registered commands

The hub is the local server. It runs one registered command at a time. See [commands by workflow step](../WORKFLOW.md#commands-by-step).

## Command reference

In the examples, [`"$AT"`](#run-the-hub-and-cli) points to `bin/agent-talk`. Brackets mark optional arguments.

~~~text
agent-talk compose [--text] ACTIVITY|@PROFILE [PART...]
agent-talk track PROJECT PROFILE TASK --request-id ID
agent-talk run PROJECT PROFILE TASK ACTIVITY|@PROFILE [PART...] --pin DIGEST --request-id ID < task.md
agent-talk show ATTEMPT
agent-talk assess ATTEMPT verified|failed
~~~

- `compose` previews [instructions](prompts.md#profiles) as JSON or readable text. It creates no attempt.
- `track` submits a registered check with empty stdin. `run` adds the reviewed prompt and a Task heading to plain UTF-8 text (1–65,536 bytes, not blank). The hub adds a final newline if needed. Do not send a complete task preview.
- Both print the attempt ID on acceptance (HTTP 202). You can close the terminal. A zero CLI exit means acceptance, not completion. The server rejects command, directory and environment overrides.
- `show` retrieves the state, timing, exit, prompt manifest and assessment as JSON. `assess` records one decision after completion. Success prints nothing.

PROJECT selects a registration. PROFILE selects its command. TASK is a label, not a file lookup. Use 1–40 ASCII letters, digits, underscores or hyphens per label and request ID. Use a unique request ID across the hub. If the response is lost, repeat the identical submission with the **same ID**. Changed requests and unrelated work while busy return HTTP 409. A deliberate new attempt needs a new request ID. Credential rotation invalidates request fingerprints; check history before retrying.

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

Restart the hub after editing the configuration or rotating the token. Trust the local listener before starting the CLI: it sends a bearer token over loopback HTTP.

Profiles require an absolute executable, fixed string arguments and a timeout of 1–86,400,000 ms. Optional `env` lists permitted variable names (default none); `retention_days` defaults to 0 for metadata only (maximum 365). Targets and tools select prompt guidance, not permissions.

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

After the first attempt finishes, submit `"$AT" track p2 a2 t2 --request-id example-2`. The second command exits with status 1. Neither needs a model.

## Try a task preview without a model

[Preview AUTH-1](../WORKFLOW.md#preview-a-task) locally. This checks the definition and prints the prompt without submitting work.

## Try a prompt without a model

`@plan` selects reusable instructions. `a1` identifies a registered execution profile. Neither grants permissions.

Preview the instructions, tool policy and digest for a planning task:

~~~sh
"$AT" compose --text @plan
~~~

Paste the value after `Digest:`. The pin covers the prompt, not private task text. The registered command reads stdin. The hub discards its output.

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

## Current limits

- Use trusted foreground commands. They inherit your permissions. Prompt instructions cannot enforce tool restrictions.
- After an interruption, check whether the command is still running before you retry.
- Local users can see dashboard summaries, not task labels or API details. Use opaque labels.
- SQLite stores metadata in `data/attempts.sqlite3`, not task text or command output. Pi instrumentation and telemetry export are not active.
