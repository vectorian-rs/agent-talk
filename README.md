# Agent Talk

One local dashboard measures work across projects. Start with instrumentation alone.
Optionally compose Markdown prompts and run one task at a time. No harness plugin or skill installation.

[Run one prompt by hand](docs/manual-trial.md). Inspect the exact input before starting a tool-free Pi trial.

## Start once

Use Elixir 1.18 or later, OTP 27 or later, Bash, curl and jq. Pinned runs also need shasum.
Install a C toolchain if Exqlite cannot download a native build.

~~~sh
mix deps.get
mix test
mix run --no-halt
~~~

Open [127.0.0.1:4737](http://127.0.0.1:4737/). Keep this process running on a trusted, single-user machine.
In a second terminal, set the client path from the same checkout. Then work from any project directory.

~~~sh
AT="$PWD/bin/agent-talk"
"$AT" track p1 a1 t1 -- true
"$AT" track p2 a2 t2 -- false
~~~

The second command deliberately exits with status 1. Both attempts appear in the same dashboard.
Replace the sample commands with local checks or agent commands. The client preserves their output and exit status.
Use opaque project, agent and task labels: 1–40 ASCII letters, digits, underscores or hyphens.
Reuse the task label across retries. Each invocation gets a separate attempt ID on stderr.

## Opt into orchestration

Choose a [profile](prompts/ad2aebb85ee4-config.json) before starting a task. Preview the exact files and review the digest first.

~~~bash
"$AT" compose @build roles/backend stacks/rust | jq '{config, config_digest, renderer, allowed_tools, components, digest, prompt}'
AGENT_TALK_PIN="${REVIEWED_DIGEST:?set the reviewed digest}" "$AT" run p1 a1 t1 @build roles/backend stacks/rust -- cat < task.md
~~~

Profiles declare external tools. Only selected tools add instructions. They do not enforce permissions or restrict a shell.
See [profile selection](docs/prompts.md#profiles) for when to use each combination. The examples below select parts manually.
The client executes the command in the caller's directory. The server never executes a submitted command.

~~~sh
"$AT" compose build roles/backend stacks/rust | jq -r .prompt
"$AT" compose plan tooling/fd tooling/rg | jq .parts
"$AT" compose plan tooling/git tooling/gh tooling/jq | jq .parts
"$AT" compose simplify tooling/ast-grep | jq .parts
"$AT" compose verify verification/property verification/mutation | jq .parts
"$AT" compose verify verification/simulation | jq .parts
"$AT" compose verify verification/unit verification/integration | jq .parts
"$AT" compose verify verification/performance | jq .parts
"$AT" compose verify verification/formal verification/tla tooling/mise | jq .parts
"$AT" compose verify roles/frontend stacks/astro tooling/mise tooling/bun | jq .parts
printf '%s\n' 'Check that the example accepts empty input.' |
  "$AT" run p1 a1 t3 verify roles/backend stacks/elixir -- cat
~~~

The last example prints the composed input without calling a model. Replace `cat` with a trusted command that reads stdin.
Use `run` for nonempty text tasks only. Task text is input, never a shell command.
The command inherits local permissions. This is not a sandbox. Never use an issue body as a command.

| Stage | Result |
|---|---|
| Plan | One testable outcome, owner, constraints and acceptance checks |
| Build | A working change through its caller |
| Simplify | Less complexity with the same behavior, or no change |
| Verify | Independent evidence for each criterion, including refusals and gaps |
| Deploy | Readiness report unless the project explicitly authorizes a release |
| Troubleshoot | Reproduction, cause and a proposed regression check |

Use the first four stages for a change. Deploy only when needed. Troubleshoot on failure, then repeat the affected checks.
Choose [verification methods](docs/prompts.md#verification-methods) by risk. Use every check the project requires.
Verification covers the delivered outcome, not just backend code. Select the backend role only for backend work.
For concurrency, retries or recovery, select [TLA+ modeling](docs/prompts.md#tla-modeling) with the Rust checker.
Stack and tooling prompts are independent. They do not install or run tools.
Team handoff is optional. No automatic dispatch, approval, retry or deployment occurs.

## Measure results

Use [Pi event instrumentation](docs/instrumentation.md) for a trusted Pi JSONL command. Ordinary tracking leaves stdout unchanged.

~~~bash
"$AT" --pi-json track demo pi trial -- pi -p --mode json --no-session --no-tools --no-extensions --no-mcp < task.md
"$AT" show "$ATTEMPT_ID" | jq '{manifest, pi, exit, outcome}'
~~~

Use the attempt ID printed on stderr. The client prints only the last assistant text in JSONL mode.
The [manual trial](docs/manual-trial.md) shows a pinned composition with this same reader.
[Replay the public prompt](docs/prompts.md#replay-a-composition) without repeating the task. The actual model input remains unknown.

Check the evidence in the owning project. Explicitly assess a completed attempt once:

~~~sh
"$AT" assess "$ATTEMPT_ID" verified
~~~

Use `failed` if the evidence fails. Leave the outcome unset when evidence is missing.
Exit zero is a process result, not a verification decision. Assessments are local observations, not approvals.
The dashboard groups attempts by project, agent, stage and prompt digest. Time includes the client round trip.
Mean time excludes unfinished attempts and includes failures. Missing completions remain unknown after interruption.
Compare the same tasks at the same revision and permissions. Change one prompt at a time.
Check assessment coverage and repeat attempts before comparing speed. Do not rank unrelated projects by elapsed time.

The [GEPA experiment plan](docs/gepa.md) connects prompt versions to exact text, scored cases and actionable feedback.

## Boundaries

- The hub binds only to loopback. It has no user authentication or tenant isolation. Never expose it through a proxy.
- Local clients share the dashboard. Use only non-sensitive aliases. Do not put project names, paths or secrets in labels.
- SQLite stores attempt metadata, the resolved prompt manifest and optional Pi summary. It never stores the answer.
- The client does not send task text, command arguments, output, source files or credentials to the hub.
- The selected command receives the task. Its own network and retention rules still apply.
- A failed start blocks execution. A failed completion warns without repeating work. Check effects before retrying.
- Stop the server before deleting `data/attempts.sqlite3` to clear history. Keep local data out of Git.

See [project consumption and prompt design](docs/prompts.md) for version pins, sources and extension rules.
