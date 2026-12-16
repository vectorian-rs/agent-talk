# Agent Talk

Agent Talk records local commands in SQLite. One dashboard shows attempts across projects.
One Elixir project contains the CLI, HTTP API and dashboard.
The CLI runs commands in the caller's directory. The hub resolves Markdown prompts and stores results.

## Start the hub

Use a trusted Unix workstation with Elixir 1.19 or later and OTP 28.4 or later.
Install a C compiler and Make for Exile. Install a C++ compiler if erlexec cannot download its native monitor.
Use a regular user account. Keep the compiled checkout in place.
The examples use `jq` to select JSON fields.

~~~sh
mix deps.get
mix test --warnings-as-errors
mix run --no-halt
~~~

Open [127.0.0.1:4737](http://127.0.0.1:4737/). Keep the hub running.
Open a second terminal in the same checkout. Set the client path once per terminal.

~~~sh
AT="$PWD/bin/agent-talk"
"$AT" track p1 a1 t1 -- true
"$AT" track p2 a2 t2 -- false
~~~

The second command exits with status 1. Check both attempts on the dashboard.
Use the same client from any project directory. Each attempt gets a separate ID on stderr.
Use 1–40 ASCII letters, digits, underscores or hyphens for each label. Reuse the task label for retries.

## Run a command

Use `track PROJECT AGENT TASK -- COMMAND [ARG...]` to measure a command.
The client starts the executable directly. It preserves the working directory, arguments, streams and exit status.
The command inherits local permissions. Choose a trusted executable. Keep task text on stdin.

Each invocation starts an Elixir VM. Plain tracking inherits the terminal streams.
Exile supplies pipes for `run` and `--pi-json`. The CLI writes stdin while it reads stdout.
The erlexec monitor stops the registered command group if the CLI exits. Registration follows launch.
Check for surviving processes after interruption, especially during startup. Detached processes can leave the group.
Use foreground commands. Check the result before you retry.

## Compose a prompt

Choose a [profile](docs/prompts.md#profiles). Check the component order, tool policy, prompt and digest.

~~~sh
"$AT" compose @build roles/backend stacks/rust | jq '{config, config_digest, renderer, allowed_tools, components, digest, prompt}'
~~~

Save the reviewed digest as `REVIEWED_DIGEST`. Run this local check with a nonempty text file:

~~~sh
AGENT_TALK_PIN="${REVIEWED_DIGEST:?set the reviewed digest}" "$AT" run p1 a1 t1 @build roles/backend stacks/rust -- cat < task.md
~~~

The client checks the prompt digest. It sends the prompt and task to `cat` through stdin.
Replace `cat` with a trusted program that reads stdin. The hub receives only the selection, labels and pin at startup.
Enforce tool permissions in the harness or runtime. Profiles supply instructions only.

For manual selection, specify the stage first. Add each required part in order.

~~~sh
"$AT" compose plan tooling/fd tooling/rg
"$AT" compose build roles/backend stacks/rust
"$AT" compose simplify tooling/ast-grep
"$AT" compose verify roles/frontend stacks/astro tooling/mise tooling/bun
"$AT" compose verify verification/formal verification/tla tooling/mise
~~~

| Stage | Result |
|---|---|
| Plan | One testable outcome, owner, constraints and acceptance checks |
| Build | A working change through its caller |
| Simplify | A simpler implementation with the same behavior, or a decision to keep the code |
| Verify | Evidence and gaps for each criterion, including refusals |
| Deploy | A readiness report unless the project authorizes a release |
| Troubleshoot | A reproduction, cause and proposed regression check |

Choose [verification methods](docs/prompts.md#verification-methods) by risk. Run every check that the project requires.
The owner selects each task, retry, handoff and deployment.

## Measure results

For Pi, follow the [manual trial](docs/manual-trial.md). Use [JSONL](docs/instrumentation.md) for event metrics.
The client returns the last assistant text locally. Use the attempt ID from stderr to inspect the result.

~~~sh
"$AT" show "$ATTEMPT_ID" | jq '{manifest, pi, exit, outcome}'
~~~

[Replay the public prompt](docs/prompts.md#replay-a-composition) without repeating the command. The actual model input remains unknown.
Check the evidence in the owning project. Record one assessment after completion:

~~~sh
"$AT" assess "$ATTEMPT_ID" verified
~~~

Use `failed` for a demonstrated failure. Leave the outcome unset if evidence is missing.
The dashboard records exit status and assessment separately. The project controls approval.

The dashboard groups attempts by project, agent, stage and prompt digest. Elapsed time includes the client round trip.
Mean time includes failures and excludes unfinished attempts. Interrupted attempts can lack a completion record.
Compare the same tasks at the same revision and permissions. Check assessment coverage and retry counts.
The [GEPA proposal](docs/gepa.md) describes a separate trial for one planning prompt.

## Local data and permissions

- Keep the hub on loopback. All local users share access. The hub has no authentication or tenant isolation.
- Use opaque labels. Exclude project names, paths and secrets.
- SQLite stores attempt metadata, the public manifest and optional Pi metrics.
- Keep task text, command arguments, output, source files and credentials on the client.
- Check the selected command's network access and retention policy before sending private data.
- A failed start blocks execution. A failed completion produces a warning. Check effects before retrying.
- Stop the hub before deleting `data/attempts.sqlite3` to clear history. Keep local data out of Git.

See [shared prompts](docs/prompts.md) for version pins, sources and publication rules.
