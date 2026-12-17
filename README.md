# Agent Talk

Agent Talk lets you preview what an agent will receive, track a command and review its result. Compare attempts across projects and prompt versions on one dashboard.

| I want to… | Use |
|---|---|
| See one task and its instructions without running it | [Preview a task](#preview-one-task-from-a-plan) |
| Record a command’s exit code and duration | [Track a command](#run-the-hub-and-cli) |
| Review a prompt and run the exact version I approved | [Compose and run](#try-a-prompt-without-a-model) |
| Inspect a result and record my decision | [Review an attempt](#review-an-attempt) |

An exit code of zero means the command succeeded. Only your assessment marks the work verified.

See [specification, task, execution and result](docs/contracts.md) for the versioned task design and a worked example.

## Preview one task from a plan

Read the combined instructions for [ROOT-1](examples/checkout/ROOT-1.json) without starting a hub or calling a model:

~~~sh
mix task.preview examples/checkout/project.json ROOT-1 examples/checkout/ROOT-1.json
~~~

The [preview](examples/checkout/ROOT-1.preview.md) ends with the task description. See [ordered tasks and JSON output](docs/tasks.md#preview-one-task-now) for a review with dependencies.

## Plan, Build, Deploy

- **Plan:** Define the contract, split the work into tasks, and decide what evidence each task needs.
- **Build:** Implement the change and verify it before release. Create and review ordinary tests as one pair of tasks; use the [TLA+ prompt pair](docs/prompts.md#tla-modeling) when concurrency, ordering or recovery calls for a bounded model.
- **Deploy:** Review the verification evidence for the exact revision and target. Release only with explicit approval.

Agent Talk tracks individual attempts; it does not dispatch these phases automatically. See [the workflow and prompt layout](docs/prompts.md#plan-build-deploy).

## Start the hub

One hub tracks attempts across projects. Register each project once, then use its ID and execution profile to record work.

### Register two example projects

The first project has three targets: a Rust API, an Astro website and Terraform infrastructure. These settings describe the project. For a standalone prompt, [select the stack explicitly](docs/prompts.md#profiles).

<details>
<summary>Create the example projects and private hub configuration</summary>

Run once with shell tracing off. This creates two empty project directories and refuses to overwrite an existing configuration. Use absolute paths without symlinks.

~~~sh
(
  set -eC
  umask 077
  root="$HOME/.config/agent-talk"
  mkdir -p "$root" "$HOME/at-demo/p1" "$HOME/at-demo/p2"
  chmod 700 "$root"
  cat > "$root/config.json" <<EOF
{
  "token": "$(openssl rand -hex 32)",
  "projects": {
    "p1": {
      "directory": "$HOME/at-demo/p1",
      "targets": {"api": ["rust"], "web": ["astro"], "infra": ["terraform"]}, "tools": ["rg"],
      "profiles": {"a1": {"executable": "/bin/cat", "args": [], "timeout_ms": 5000}}
    },
    "p2": {
      "directory": "$HOME/at-demo/p2",
      "targets": {"web": ["astro"]}, "tools": [],
      "profiles": {"a2": {"executable": "/bin/sh", "args": ["-c", "exit 1"], "env": [], "timeout_ms": 5000}}
    }
  }
}
EOF
)
~~~

Keep the directory private (0700) and the file owner-only (0600). To use another location, set `AGENT_TALK_CONFIG` to the same absolute **path** in both terminals. Never put the token in an environment variable or an argument. Restart the hub after editing the config or rotating the token. Trust the local listener before starting the CLI: it sends a bearer token over loopback HTTP.

Profiles require an absolute executable, fixed string arguments and a timeout of 1–86,400,000 ms. Optional `env` lists permitted variable names (default none); `retention_days` defaults to 0 for metadata only (maximum 365). Targets and tools select prompt guidance, not permissions.
</details>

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
The CLI prints each attempt ID on stderr. Use a registered project and execution profile, then an opaque task label.
Use 1–40 ASCII letters, digits, underscores or hyphens per label. Reuse the task label for a manual retry.

## Try a prompt without a model

Preview the instructions, allowed tools and digest for a planning task:

~~~sh
"$AT" compose --text @plan
~~~

Review the prompt, then paste the value after `Digest:` at the prompt below. The command prints the exact input a model would receive. See [a complete text and JSON example](docs/prompts.md#use-one-checkout-across-projects).

~~~sh
printf 'Reviewed digest: '
read -r pin
printf '%s\n' 'Plan a check for blank names.' | AGENT_TALK_PIN="${pin:?}" "$AT" run p1 a1 t3 @plan -- cat
~~~

## Review an attempt

Set `ATTEMPT_ID` to the ID printed by the CLI. Inspect the result and check the work against the task before recording your decision.

~~~sh
"$AT" show "${ATTEMPT_ID:?set the attempt ID}"
"$AT" assess "$ATTEMPT_ID" verified
~~~

Use `failed` for a demonstrated failure. Leave missing evidence unassessed. Each completed attempt accepts one decision.

## Current limits

- Use trusted foreground commands. They inherit your permissions. Prompt instructions cannot enforce tool restrictions.
- After an interruption, check whether the command is still running before you retry.
- A failed start blocks execution. A failed completion warns once. Check effects before retrying.
- Local users can see dashboard summaries, not task labels or API details. Keep secrets out of labels. Check each harness's network and retention settings.
- SQLite stores labels, timing, exit, assessment, prompt manifest and optional Pi summary in `data/attempts.sqlite3`.
- The current CLI keeps task text, arguments and answers outside the hub. It sends no OpenTelemetry data to Honeycomb.

## Guides

| Goal | Guide |
|---|---|
| Follow the server roadmap | [Requirements](docs/mvp-spec.md), [implementation plan](docs/implementation-plan.md) and [release gates](docs/mvp-verification.md#release-gates) |
| Select, publish or replay prompt files | [Shared prompts](docs/prompts.md) |
| Run Pi with an approved model and budget | [Manual trial](docs/manual-trial.md) |
| Understand event accounting and private fingerprints | [Instrumentation](docs/instrumentation.md) |
| Prepare a future evaluation dataset | [GEPA proposal](docs/gepa.md) |
