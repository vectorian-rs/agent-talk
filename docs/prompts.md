# Shared prompts

Start with [one activity from a plan](tasks.md). Use a profile for a reusable standalone selection.

## Profiles

Choose a profile. Add relevant roles, stacks and methods. The profile lists allowed tools. Enforce permissions in the harness or runtime.
The [pinned catalog](../prompts/4ca9ec1f3083-config.json) selects one version of each Markdown file and defines the profiles.

~~~sh
agent-talk compose @build roles/backend stacks/rust
agent-talk compose @build roles/backend stacks/elixir
agent-talk compose @build roles/frontend stacks/astro
agent-talk compose @verify-change roles/backend stacks/rust verification/property
~~~

Each profile lists its base prompts. Plan, build and simplify select both. Verification selects only standard English.
Manual selection adds no base prompts. Use `agent-talk compose build/implement base/ponytail` to select one.

The build profile lists git, fd, rg, mise and jq. Rust adds Cargo. Elixir adds Mix. Astro adds Bun.
Only `guidance` loads tool instructions. The build profile loads mise guidance.

Example: fix a Rust API response. Inspect the Git diff, find modules with fd and trace callers with rg.
Use the project's mise tasks for Cargo tests. Check a synthetic JSON response with jq. No GitHub access is necessary.
Preview with `agent-talk compose @build roles/backend stacks/rust | jq '{allowed_tools, components, prompt}'`.

An empty list instructs the agent to use no external tools. Guidance must reference an allowed tool. Repeated tools and inline tooling parts invalidate profiles.
Pi uses `--tools` to select harness tools. Bash can start other executables with its local permissions.
Use a separate runtime policy to restrict child processes. Obtain explicit permission to publish, deploy or change credentials.

| Choose | When |
|---|---|
| `@plan` or `@plan-team` | Scope a task alone or prepare an explicit handoff. |
| `@build roles/backend stacks/elixir` or `@build roles/backend stacks/rust` | Implement a backend change in a project that uses mise. |
| `@build roles/frontend stacks/astro` | Implement an Astro frontend change with mise and Bun. |
| `@simplify` | Review a working change for unnecessary complexity. |
| `@verify-change` | Check a rule and its real caller with unit and integration tests. |
| `@verify-protocol` | Check protocol properties with TLA+ through mise. |
| `@verify-performance` | Measure a workload against an agreed budget. |
| `@deploy` or `@troubleshoot` | Check release readiness or investigate a failure. Neither grants authority. |

Select one profile. Never append tool permissions. Use manual selection for unprofiled previews. Tracking alone loads no profile.
The profile selects logical parts. Preview resolves them to ordered hash-prefixed paths in `components`.
Pin the reviewed composition digest for execution. The same profile name can refer to different versions.

## Use one checkout across projects

These examples use the current CLI. The [MVP](mvp-spec.md) moves command selection and execution to the server.

Install one reviewed Agent Talk revision on the workstation. Run one hub and point all clients at that checkout.
Keep project files, checks and release policy in the owning project. For the server MVP, read [plan progress](mvp-spec.md#planned-task-api) through the API.
Record the selection and optional approved digest there.

Preview the exact selection before accepting a new digest:

~~~sh
"$AT" compose build/implement-backend stacks/elixir | jq '{parts, digest, prompt}'
~~~

Record the reviewed digest beside the project's task definition. In a later session, pass that saved value unchanged:

~~~sh
AGENT_TALK_PIN="${REVIEWED_DIGEST:?set the approved digest}" "$AT" run p1 a1 t1 build/implement-backend stacks/elixir -- cat < task.md
~~~

Use only the saved digest for the pin. The server rejects stale pins.
The client also hashes the returned prompt before passing it on. The digest excludes the private task and command.
Check the author and Git revision separately.
One hub serves one active catalog. An incompatible pin blocks work until the owner reviews the change.

## Replay a composition

From the compiled Agent Talk checkout, pass a stored manifest to the same reader used for execution:

~~~sh
"$AT" show "$ATTEMPT_ID" | mix run --no-start --no-compile -e '
  attempt = JSON.decode!(IO.read(:stdio, :eof))
  replay = AgentTalk.Prompts.replay!("prompts", attempt["manifest"])
  IO.write(replay.prompt)
'
~~~

Replay prints the public prompt. It starts no task and creates no attempt.
The reader loads the recorded catalog. It returns the ordered paths and verified Markdown bytes in `replay.files`.
It rejects missing files, changed bytes, order, policy or renderer, and digest mismatches.
The reader identifies the two catalogs that lack renderer IDs by their full hashes. It uses only the recorded base prompts.
Only composed attempts support replay. The manifest excludes the task, harness context and model request.

## Composition

| Folder | Selection | Responsibility |
|---|---|---|
| `base/` | First, in explicit selection order | Ponytail, standard English |
| `plan/`, `build/`, `deploy/` | Exactly one activity | [Select by input and output](tasks.md) |
| `roles/` | Optional | Frontend or backend checks |
| `stacks/` | Optional | Astro, TypeScript, Terraform, Rust or Elixir conventions |
| `tooling/` | Optional | mise, Cargo, Mix, Bun, tla, fd, rg, RTK, Hashline, Git, gh, jq and ast-grep |
| `verification/` | Optional | [Select by risk](#verification-methods) |
| `team/` | Optional | Owner, evidence and next decision |

Use `tooling/mise` with any stack. Add `tooling/bun` only when the project uses Bun. Astro requires neither prompt.
Use `tooling/fd` for paths and `tooling/rg` for content. Select `tooling/rtk` only for optional output reduction.
Select `tooling/hashline` only for an editor that rejects stale line hashes. These anchors differ from prompt digests.
Use `tooling/git` for local changes, `tooling/gh` for GitHub and `tooling/jq` for JSON assertions.
Use `tooling/ast-grep` for syntax patterns.
Instrumentation-only tracking selects no prompt. For other tasks, append optional parts in the requested order.
The catalog rejects unknown names, duplicate selections and extra activities. Project rules override reusable guidance.
Write one focused instruction per file. Use a short lowercase slug with hyphens, for example `stacks/example.md`.
Never edit a published file. For a revision, write an unprefixed draft beside the old file, such as `stacks/rust.md`.
For profile edits, copy the active configuration to a draft outside the catalog. Edit only the draft.
Run `mix prompts.hash [draft.json]`. The task sorts object keys and preserves array order. It prints the configuration filename and full SHA-256.
Publication requires local hard links. The task retains existing files. It accepts identical bytes and rejects conflicts.
Keep old versions. Review the diff, remove drafts and set `catalog_digest` in `config/config.exs` to the reviewed full hash.
Run `mix test`, restart the hub and review the new preview. The loader checks configuration bytes and all full file digests.

Hash the exact file bytes with SHA-256. Use the first 12 lowercase hexadecimal digits, a hyphen and the slug.
The loader checks names and hashes at startup. The composition digest uses all 64 hex digits.
It covers the ordered files joined with one LF and, for profiles, the generated tool policy. Keep UTF-8 and LF endings. A changed file changes every dependent digest.

## Verification methods

Choose the methods that address the risk. The `build/verify` activity loads only the selected methods.
Use `build/implement` to add missing tests. Use `build/verify` to run existing checks and report gaps without changing the product.

| Selection | Question | Evidence |
|---|---|---|
| `verification/unit` | Does one rule give the specified result? | Deterministic examples, boundaries and failures |
| `verification/integration` | Do components work together through the real caller? | Results, stored effects and isolation |
| `verification/performance` | Does the workload meet its budget? | Comparable repeated measurements against a threshold |
| `verification/property` | Does the rule hold across generated inputs? | Seeds and minimized counterexamples |
| `verification/mutation` | Can tests detect deliberate faults? | Detecting tests and classified survivors |
| `verification/simulation` | Can event ordering or faults break recovery? | Replayable schedules and invariant checks |
| `verification/formal` | What holds under explicit assumptions? | Checked properties, scope and remaining obligations |

Add `verification/tla` for TLA+ model checking.

## TLA+ modeling

Select `verification/tla` for behavior that depends on action order. Select the application stack separately.
Use `build/create-formal-verification` to write the model and configurations. Use `build/verify` to check them independently without editing the design.
Use the project's pinned checker task first. For a standalone model, the Rust [tla-checker](https://crates.io/crates/tla-checker) CLI uses this form:

~~~sh
tla --version
tla Model.tla --config Design.cfg --max-states 100000 --json
tla Model.tla --config Mutant.cfg --max-states 100000 --json
~~~

Replace the filenames and exploration limit with the approved profile. Check the named property, trace and exit code.
Use `--check-liveness` only with explicit temporal properties and fairness assumptions. Report unsupported or incomplete checks separately.

## Design references

These prompts summarize the practices in the following sources. Each file contains only Markdown.

| Reference | Adopt | Leave out |
|---|---|---|
| [Ponytail](https://github.com/DietrichGebert/ponytail/blob/c01848810e995f356b91dfcf5d1d24fa8c5dda67/AGENTS.md) | Check existing behavior and prefer the smallest complete change | Harness setup and global installation |
| [Planning](https://github.com/addyosmani/agent-skills/tree/57d90c8b288b6d87787e6451f24af6e095ef4488/skills/planning-and-task-breakdown) | Small tasks with explicit dependencies and checks | Parallel dispatch and prescribed planning files |
| [Simplification](https://github.com/addyosmani/agent-skills/tree/57d90c8b288b6d87787e6451f24af6e095ef4488/skills/code-simplification) and [review](https://github.com/addyosmani/agent-skills/tree/57d90c8b288b6d87787e6451f24af6e095ef4488/skills/code-review-and-quality) | Preserve behavior and check concrete risks | A mandatory separate reviewer for each concern |
| [Shipping](https://github.com/addyosmani/agent-skills/tree/57d90c8b288b6d87787e6451f24af6e095ef4488/skills/shipping-and-launch) and [debugging](https://github.com/addyosmani/agent-skills/tree/57d90c8b288b6d87787e6451f24af6e095ef4488/skills/debugging-and-error-recovery) | Recovery checks and evidence before repairs | A universal release procedure |
| [Instrumentation](https://github.com/addyosmani/agent-skills/tree/57d90c8b288b6d87787e6451f24af6e095ef4488/skills/observability-and-instrumentation) | Define success before measuring it | Raw session transcripts and vendor-specific event formats |
