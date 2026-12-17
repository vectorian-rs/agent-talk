# Track local commands

See [commands by workflow step](../WORKFLOW.md#commands-by-step). To inspect a JSON task without starting an attempt, use [local task preview](tasks.md#preview-one-task-now).

## Command reference

In the examples, [`"$AT"`](#run-the-hub-and-cli) points to `bin/agent-talk`. Brackets mark optional arguments. The `|` separates alternatives.

~~~text
agent-talk compose [--text] ACTIVITY|@PROFILE [PART...]
agent-talk [--pi-json] track PROJECT PROFILE TASK -- COMMAND [ARG...]
agent-talk [--pi-json] run PROJECT PROFILE TASK ACTIVITY|@PROFILE [PART...] -- COMMAND [ARG...] < task.md
agent-talk show ATTEMPT
agent-talk assess ATTEMPT verified|failed
~~~

| Command | Input and result |
|---|---|
| `compose` | Preview one [activity or prompt profile](prompts.md#profiles) plus optional parts. Get JSON by default or readable text with `--text`. No attempt starts. |
| `track` | Run the command after `--` in your current directory. Pass standard input through unchanged. |
| `run` | Set [`AGENT_TALK_PIN`](#try-a-prompt-without-a-model) to the reviewed prompt digest. Read nonblank UTF-8 text from a file or pipe. Send the prompt, a Task heading and the text to the command after `--`. |
| `show` | Get one attempt as JSON. It includes timing, exit status, assessment and optional prompt and Pi details. It excludes command output. |
| `assess` | Record a final decision for a completed attempt. Success produces no output. Use `show` to confirm it. |

**Which ID?** In `track web checks AUTH-4 -- …`, `web` is the registered project and `checks` is its execution profile. `AUTH-4` is a label, not a file lookup. For `show` and `assess`, use the 32-character attempt ID from stderr. Each run has a new ID.

**Which input?** Use `track` for a test command or a complete, reviewed input. Use `run` for task text alone. Neither reads a task definition by ID. Passing a full task preview to `run` repeats the prompt.

Both commands return the local command’s exit status. For [Pi usage metrics](manual-trial.md#3-run-pi-once), put `--pi-json` before `track` or `run`. Use Pi’s `--mode json`. The CLI prints the answer and sends the usage summary to the hub.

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

The hub checks the project and profile before recording an attempt. Commands still run locally with your permissions. Profile settings do not yet restrict local commands, arguments, environment or runtime.

### Run the hub and CLI

In the Agent Talk checkout, start the hub:

~~~sh
mix run --no-halt
~~~

Open [the dashboard](http://127.0.0.1:4737/). Keep the hub running.
In a second terminal, set the absolute client path from the same checkout. Use it from any project directory.

~~~sh
AT="$PWD/bin/agent-talk"
"$AT" track p1 a1 t1 -- /bin/cat </dev/null
"$AT" track p2 a2 t2 -- /bin/sh -c 'exit 1'
~~~

Check both attempts on the dashboard. The second command exits with status 1. Neither command needs Pi or a model.
The CLI prints each attempt ID on stderr. The three labels identify the project, execution profile and task.
Use 1–40 ASCII letters, digits, underscores or hyphens per label. Reuse the task label for a manual retry.

## Try a task preview without a model

To see exactly what a command receives, use the example `p1` project. Run this from the Agent Talk checkout:

~~~sh
(
  input=$(mktemp) || exit 1
  trap 'rm -f "$input"' EXIT
  mix task.preview examples/auth/project.json AUTH-1 examples/auth/AUTH-1.json > "$input" &&
    "$AT" track p1 a1 AUTH-1 -- /bin/cat < "$input"
)
~~~

Check that the prompt appears once and AUTH-1 comes last. If preview fails, the command after `&&` does not start. The hub records the `cat` attempt, not the task definition.

## Try a prompt without a model

`@plan` selects reusable instructions. `a1` identifies a registered execution profile. Neither grants permissions.

Preview the instructions, tool policy and digest for a planning task:

~~~sh
"$AT" compose --text @plan
~~~

Review the prompt. Paste the value after `Digest:` below. `AGENT_TALK_PIN` must match the prompt for the same selection. It does not cover the task text. Here `cat` prints the input instead of calling an agent. See [a complete text and JSON example](prompts.md#use-one-checkout-across-projects).

~~~sh
printf 'Reviewed digest: '
read -r pin
printf '%s\n' 'Plan a check that a sign-in link works only once.' | AGENT_TALK_PIN="${pin:?}" "$AT" run p1 a1 t3 @plan -- cat
~~~

## Review an attempt

Copy the attempt ID from stderr. `exit` and `elapsed_ms` are `null` until the hub records completion. `outcome` stays `null` until assessment.

~~~sh
printf 'Attempt ID: '
read -r id
"$AT" show "${id:?}"
~~~

Compare the actual output with the acceptance criteria. For example, `cat` can show that the prompt appears once. It cannot prove that sign-in works. Record `verified` only for the result you checked.

~~~sh
"$AT" assess "$id" verified
~~~

Use `failed` instead for a demonstrated failure. Leave missing evidence unassessed. Each completed attempt accepts one decision.

## Current limits

- Use trusted foreground commands. They inherit your permissions. Prompt instructions cannot enforce tool restrictions.
- After an interruption, check whether the command is still running before you retry.
- A failed start blocks execution. A failed completion warns once. Check effects before retrying.
- Local users can see dashboard summaries, not task labels or API details. Keep secrets out of labels. Check each harness's network and retention settings.
- SQLite stores labels, timing, exit, assessment, prompt manifest and optional Pi summary in `data/attempts.sqlite3`.
- The current CLI keeps task text, arguments and answers outside the hub. It sends no OpenTelemetry data to Honeycomb.
