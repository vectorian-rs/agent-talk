# Track local commands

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

## Try a prompt without a model

`@plan` selects reusable instructions. `a1` identifies a registered execution profile. Neither grants permissions.

Preview the instructions, allowed tools and digest for a planning task:

~~~sh
"$AT" compose --text @plan
~~~

Review the prompt. Paste the value after `Digest:` below. The `run` command sends the prompt and task to `cat`, which prints them. See [a complete text and JSON example](prompts.md#use-one-checkout-across-projects).

~~~sh
printf 'Reviewed digest: '
read -r pin
printf '%s\n' 'Plan a check for blank names.' | AGENT_TALK_PIN="${pin:?}" "$AT" run p1 a1 t3 @plan -- cat
~~~

## Review an attempt

Copy the attempt ID from stderr. Check `exit`, `elapsed_ms` and `outcome`. A missing completion leaves exit and duration null.

~~~sh
printf 'Attempt ID: '
read -r id
"$AT" show "${id:?}"
~~~

Compare the result with the task. Record `verified` only if the evidence meets all acceptance criteria.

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
