# Agent Talk

Agent Talk compares local task attempts across projects, agents and prompt versions.
It records execution results separately from your assessment of the work.

**MVP status: incomplete.** The current CLI runs commands. The target server owns execution, instrumentation and evidence.

[Architecture and requirements](docs/mvp-spec.md) · [Five implementation prompts](docs/implementation-plan.md) · [Verification](docs/mvp-verification.md)

## Preview one task from a plan

Use [Plan, Build and Deploy](docs/tasks.md) to classify work. Set the project stacks and tools once.
After setup, preview a frontend task in the Agent Talk checkout without a hub or model:

~~~sh
mix plan.preview examples/project.json examples/plan.json B1
~~~

The preview selects one activity, Astro, TypeScript and mise. It runs no task.

## How the MVP will work

1. Register a project directory and allowed commands on one local server.
2. Submit a command by profile. For Pi, preview the prompt and submit its digest with the task.
3. Close the CLI after it prints the attempt ID. The server runs the task independently.
4. Inspect the result by ID. Check the evidence and record your assessment.

The dashboard compares attempts. SQLite keeps local history and approved evidence for future prompt evaluation.
Honeycomb receives operational telemetry through OpenTelemetry. Private inputs and outputs stay outside telemetry.

## Plan, Build, Deploy

- **Plan:** Define the contract, split the work into tasks, and decide what evidence each task needs.
- **Build:** Implement the change and verify it before release. Create and review ordinary tests as one pair of tasks; use the [TLA+ prompt pair](docs/prompts.md#tla-modeling) when concurrency, ordering or recovery calls for a bounded model.
- **Deploy:** Review the verification evidence for the exact revision and target. Release only with explicit approval.

Agent Talk tracks individual attempts; it does not dispatch these phases automatically. See [the workflow and prompt layout](docs/prompts.md#plan-build-deploy).

## Start the hub

These instructions use the **current CLI**. It starts commands in your directory and waits for them to exit.
Use a trusted Unix workstation and regular user account. The current loopback API has no authentication.
Install Elixir 1.19+, OTP 28.4+, Make and a C compiler. Install a C++ compiler if erlexec cannot download its monitor.

In the Agent Talk checkout, start the hub:

~~~sh
mix deps.get
mix run --no-halt
~~~

Open [the dashboard](http://127.0.0.1:4737/). Keep the hub running.
In a second terminal, set the absolute client path from the same checkout. Use it from any project directory.

~~~sh
AT="$PWD/bin/agent-talk"
"$AT" track p1 a1 t1 -- true
"$AT" track p2 a2 t2 -- false
~~~

Check both attempts on the dashboard. The second command exits with status 1. Neither command needs Pi or a model.
The CLI prints each attempt ID on stderr. Use opaque project, agent and task labels.
Use 1–40 ASCII letters, digits, underscores or hyphens per label. Reuse the task label for a manual retry.

## Try a prompt without a model

Preview the prompt and inspect its files, tool policy and digest. This example requires jq.

~~~sh
preview=$("$AT" compose @plan) && printf '%s\n' "$preview" | jq '{components, allowed_tools, prompt, digest}'
~~~

After review, pin the same digest. Use `cat` to see the exact input that a command receives.

~~~sh
pin=$(printf '%s\n' "$preview" | jq -er .digest)
printf '%s\n' 'Plan a check for blank names.' | AGENT_TALK_PIN="${pin:?}" "$AT" run p1 a1 t3 @plan -- cat
~~~

Set `ATTEMPT_ID` to the ID from stderr. Check the prompt and task before recording a decision.

~~~sh
"$AT" show "${ATTEMPT_ID:?set the attempt ID}"
"$AT" assess "$ATTEMPT_ID" verified
~~~

Use `failed` for a demonstrated failure. Leave missing evidence unassessed. Each completed attempt accepts one decision.

## Current limits

- Use trusted foreground commands. They inherit your permissions. Prompt instructions cannot enforce tool restrictions.
- Keep the compiled checkout in place. Check for surviving processes after interruption, especially during startup.
- A failed start blocks execution. A failed completion warns once. Check effects before retrying.
- All local users can read history. Keep secrets out of labels. Check each harness's network and retention settings.
- SQLite stores labels, timing, exit, assessment, prompt manifest and optional Pi summary in `data/attempts.sqlite3`.
- The current CLI keeps task text, arguments and answers outside the hub. It sends no OpenTelemetry data to Honeycomb.

## Guides

| Goal | Guide |
|---|---|
| Build and verify the server MVP | [Implementation plan](docs/implementation-plan.md) and [release gates](docs/mvp-verification.md#release-gates) |
| Select, publish or replay prompt files | [Shared prompts](docs/prompts.md) |
| Run Pi with an approved model and budget | [Manual trial](docs/manual-trial.md) |
| Understand event accounting and private fingerprints | [Instrumentation](docs/instrumentation.md) |
| Prepare a future evaluation dataset | [GEPA proposal](docs/gepa.md) |
