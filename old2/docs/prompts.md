# Shared prompts

## Choose instructions for a result

[Plan, Build and Deploy](design.md#task-categories) are **task categories**. The execution plan is an ordered array of tasks. The paths `plan/`, `build/` and `deploy/` group reusable instructions. A task's purpose determines its category, not the path, the `stage` reported by the composer or the output format. For example, `@plan` selects instructions for producing an execution plan; `@deploy` can help write a readiness report (Build) but cannot authorize a rollout (Deploy).

| Desired result                                         | Prompt selection on this checkout                                                     |
| ------------------------------------------------------ | ------------------------------------------------------------------------------------- |
| Specification with observable scenarios                | `plan/create-spec`                                                                    |
| Execution plan from a spec and reviewed source context | `@plan`; review with `plan/verify-plan`                                               |
| One change or a check on an exact result               | `@build`, `@simplify`, `@verify-change`, `@verify-performance` or the TLA+ pair below |
| Release readiness or incident diagnosis                | `@deploy` or `@troubleshoot`; neither grants release authority                        |

For each Build task, simplify, retest and seek [independent domain review](design.md#one-review-two-scopes). Select instructions explicitly. Choose [methods](#verification-methods) by risk, not one task per method.

The planning workspace sends `spec_path` to `plan/create-spec` for a JSON draft of the specification fields and scenarios. It sends `task_ids` to `@plan` for an ordered array of v1 tasks. The workspace supplies the schema, exact catalog paths, project guidance, registered task settings and reviewed findings. Neither activity writes the proposed files.

## Profiles

A prompt profile such as `@plan` groups instructions. An [execution profile](hub.md#register-two-example-projects) identifies a registered command configuration. The prompt's tool list is guidance. Enforce permissions in the runtime.
The [pinned catalog](../prompts/c717fd2e12d4-config.json) selects one version of each Markdown file and defines the profiles. Use short names such as `build/implement-backend` with `compose`. In [task JSON](tasks.md#read-a-task-file), use the exact catalog path, such as `build/01af86549eb8-implement-backend.md`.

```sh
agent-talk compose @build roles/backend stacks/rust
agent-talk compose build/implement-infra stacks/terraform
agent-talk compose @build roles/frontend stacks/astro
agent-talk compose @verify-change roles/backend stacks/rust verification/property
```

Each profile lists its base prompts. `@plan`, `@build` and `@simplify` select both. Verification selects only standard English.
Manual selection adds no base prompts. Use `agent-talk compose build/implement base/ponytail` to select one.

The build profile lists git, fd, rg, mise and jq. Rust adds Cargo. Astro adds Bun.
Only `guidance` loads tool instructions. The build profile loads mise guidance.

Example: fix a Rust API response. Inspect the Git diff, find modules with fd and trace callers with rg.
Use the project's mise tasks for Cargo tests. Check a synthetic JSON response with jq. No GitHub access is necessary.
Use `agent-talk compose --text @build roles/backend stacks/rust` to read the prompt and its tool policy.

An empty list instructs the agent to use no external tools. Guidance must reference an allowed tool. Repeated tools and inline tooling parts invalidate profiles.
Pi uses `--tools` to select harness tools. Bash can start other executables with its local permissions.
Use a separate runtime policy to restrict child processes. Obtain explicit permission to publish, deploy or change credentials.

| Choose                               | When                                                                                                                                              |
| ------------------------------------ | ------------------------------------------------------------------------------------------------------------------------------------------------- |
| `@plan`                              | Create an execution plan from a specification. For [v1 tasks](tasks.md#read-a-task-file), supply the schema and project settings during planning. |
| `@plan-team`                         | Add a [handoff](../prompts/team/03412f077559-handoff.md) to `@plan` for the next owner. It does not launch a team or assign work.                 |
| `@build roles/backend stacks/rust`   | Implement a backend change in a project that uses mise.                                                                                           |
| `@build roles/frontend stacks/astro` | Implement an Astro frontend change with mise and Bun.                                                                                             |
| `@simplify`                          | [Simplify a working change](../prompts/build/849b83f89c99-simplify-implementation.md) without changing behavior. Prefer clarity over fewer lines. |
| `@verify-change`                     | Check a rule and its real caller with unit and integration tests.                                                                                 |
| `@create-tla`                        | Create or improve a bounded model, its configurations and reproducible checks.                                                                    |
| `@verify-tla`                        | Independently verify a frozen model against the implementation and contract.                                                                      |
| `@verify-protocol`                   | Run the existing single-session protocol checks through mise.                                                                                     |
| `@verify-performance`                | Measure a workload against an agreed budget.                                                                                                      |
| `@deploy` or `@troubleshoot`         | Check release readiness or investigate a failure. Neither grants authority.                                                                       |

Select one profile. Never append tool permissions. Use manual selection for unprofiled previews. Tracking alone loads no profile.
The profile selects logical parts. Preview resolves them to ordered hash-prefixed paths in `components`.
Pin the reviewed composition digest for execution. The same profile name can refer to different versions.

## Use one checkout across projects

The hub selects and runs the registered command.

Use one hub for all registered projects.
Keep project files, checks and release policy in the owning project. For the server MVP, read [plan progress](mvp-spec.md#planned-task-api) through the API.
For the current CLI, use a [registered project and execution profile](hub.md#register-two-example-projects). A reviewed digest is required for every `run`.

Preview the instructions for a Rust backend task. `--text` shows the parts in order, the complete prompt and its digest. It does not create an attempt.

```sh
"$AT" compose --text build/implement-backend stacks/rust
```

```text
Parts: build/implement-backend, stacks/rust

# Implement a backend change

Trace one request through its actual caller. Reproduce the gap before editing.
Change only the assigned behavior. Test the response and stored effects on success and refusal.
Return the revision, changed contract and check results.

# Rust

Use the project's Cargo targets and feature sets. Keep ownership and error paths explicit.
Check boundary conversions and resource cleanup. Exercise relevant failure variants without relying on panics.

Digest: 0c97fce715432fe32593bcc480e656fed49e074bbcedbcd9fe910eb077d8fdd7
```

<details>
<summary>Full JSON response for the same selection</summary>

Omit `--text` for scripts. This returns the same prompt and digest, plus the source files, catalog version and renderer. The JSON below is formatted for readability.

```sh
"$AT" compose build/implement-backend stacks/rust
```

```json
{
  "config": "c1173e52a5b4-config.json",
  "prompt": "# Implement a backend change\n\nTrace one request through its actual caller. Reproduce the gap before editing.\nChange only the assigned behavior. Test the response and stored effects on success and refusal.\nReturn the revision, changed contract and check results.\n\n# Rust\n\nUse the project's Cargo targets and feature sets. Keep ownership and error paths explicit.\nCheck boundary conversions and resource cleanup. Exercise relevant failure variants without relying on panics.\n",
  "parts": ["build/implement-backend", "stacks/rust"],
  "digest": "0c97fce715432fe32593bcc480e656fed49e074bbcedbcd9fe910eb077d8fdd7",
  "stage": "build",
  "components": ["build/01af86549eb8-implement-backend.md", "stacks/ff0eb9b3f9e9-rust.md"],
  "config_digest": "c1173e52a5b445fbe9d654d835d38d7244b63de28b9395fffa17f4d180b91f34",
  "renderer": "markdown-v1"
}
```

</details>

Review your own preview, then paste its `Digest` value, not the catalog's `config_digest`. The value above belongs to this example. Use the same selection when running the task:

```sh
printf 'Reviewed digest: '
read -r REVIEWED_DIGEST
"$AT" run p1 a1 t1 build/implement-backend stacks/rust --pin "${REVIEWED_DIGEST:?}" --request-id rust-1 < task.md
```

Use only the saved digest for the pin. The server rejects stale pins.
The digest excludes the private task and command.
Check the author and Git revision separately.
One hub serves one active catalog. An incompatible pin blocks work until the owner reviews the change.

## Replay a composition

From the compiled Agent Talk checkout, pass a stored manifest to the same reader used for execution:

```sh
"$AT" show "$ATTEMPT_ID" | mix run --no-start --no-compile -e '
  attempt = JSON.decode!(IO.read(:stdio, :eof))
  replay = AgentTalk.Prompts.replay!("prompts", attempt["manifest"])
  IO.write(replay.prompt)
'
```

Replay prints the public prompt. It starts no task and creates no attempt.
The reader loads the recorded catalog. It returns the ordered paths and verified Markdown bytes in `replay.files`.
It rejects missing files, changed bytes, order, policy or renderer, and digest mismatches.
The reader identifies the two catalogs that lack renderer IDs by their full hashes. It uses only the recorded base prompts.
Only composed attempts support replay. The manifest excludes the task, harness context and model request.

## Composition

| Folder                       | Selection                          | Responsibility                                                              |
| ---------------------------- | ---------------------------------- | --------------------------------------------------------------------------- |
| `base/`                      | First, in explicit selection order | Ponytail, standard English                                                  |
| `plan/`, `build/`, `deploy/` | Exactly one activity               | [Select by input and output](tasks.md)                                      |
| `roles/`                     | Optional                           | Frontend or backend checks                                                  |
| `stacks/`                    | Optional                           | Stack conventions, such as Rust, Astro, TypeScript and Terraform            |
| `tooling/`                   | Optional                           | mise, Cargo, Mix, Bun, tla, fd, rg, RTK, Hashline, Git, gh, jq and ast-grep |
| `verification/`              | Optional                           | [Select by risk](#verification-methods)                                     |
| `team/`                      | Optional                           | Owner, evidence and next decision                                           |

Use `tooling/mise` with any stack. Add `tooling/bun` only when the project uses Bun. Astro requires neither prompt.
Use `tooling/fd` for paths and `tooling/rg` for content. Select `tooling/rtk` only for optional output reduction.
Select `tooling/hashline` only for an editor that rejects stale line hashes. These anchors differ from prompt digests.
Use `tooling/git` for local changes, `tooling/gh` for GitHub and `tooling/jq` for JSON assertions.
Use `tooling/ast-grep` for syntax patterns.
Instrumentation-only tracking selects no prompt. For other tasks, append optional parts in the requested order.
The catalog rejects unknown names, duplicate selections and extra activities. Project rules override reusable guidance.

## Publish a prompt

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

| Selection                  | Question                                             | Evidence                                             |
| -------------------------- | ---------------------------------------------------- | ---------------------------------------------------- |
| `verification/unit`        | Does one rule give the specified result?             | Deterministic examples, boundaries and failures      |
| `verification/integration` | Do components work together through the real caller? | Results, stored effects and isolation                |
| `verification/performance` | Does the workload meet its budget?                   | Comparable repeated measurements against a threshold |
| `verification/property`    | Does the rule hold across generated inputs?          | Seeds and minimized counterexamples                  |
| `verification/mutation`    | Can tests detect deliberate faults?                  | Detecting tests and classified survivors             |
| `verification/simulation`  | Can event ordering or faults break recovery?         | Replayable schedules and invariant checks            |
| `verification/formal`      | What holds under explicit assumptions?               | Checked properties, scope and remaining obligations  |

Use `@verify-protocol` for a single-session `verification/tla` check. For independent review use the pair below.

## TLA+ modeling

Use this Build workflow for a new or existing feature when action ordering, concurrency, retries or recovery matter. Prefer ordinary tests if a bounded model would not answer a distinct question.

| Profile       | Plan activity                      | Plan `methods`   |
| ------------- | ---------------------------------- | ---------------- |
| `@create-tla` | `build/create-formal-verification` | `["create-tla"]` |
| `@verify-tla` | `build/verify`                     | `["verify-tla"]` |

Use two tasks. If `M1` creates the model, set `"depends_on": ["M1"]` on the verifier. Bind the frozen candidate and neutral reproduction instructions, not the author's analysis.
The catalog rejects the wrong activity, both methods together, or either one with the combined `verification/tla` method. Plan selections do not inherit profile tool policies.

1. **Prepare the task.** Pin the implementation revision. Record the scope, original contract and acceptance criteria, allowed artifact paths, approved checker and commands, and evidence locations. For multiple features, keep one record per task so another session can resume.
2. **Create.** Run [create-tla](../prompts/verification/3b327d19f39d-create-tla.md) in a dedicated checkout. The author maps the implementation to a model, checks the baseline, and produces deliberate faults and reachability witnesses. Keep the run logs and conclusions outside the candidate.
3. **Freeze.** Capture all approved candidate files, including new files, in Git and record the tree ID (for a candidate commit, use `git rev-parse <candidate-commit>^{tree}`) and a checkout reference. Give the verifier the original task, revision and tree IDs, approved commands, and neutral reproduction instructions. Do not send the author's reasoning, conclusions, or run logs.
4. **Verify.** Run [verify-tla](../prompts/verification/b3820067341c-verify-tla.md) in a fresh session and a separate checkout. The verifier reads the implementation before the model, reruns the checks, and executes at least one independent challenge. Store the report and scratch artifacts outside the frozen tree.
5. **Decide.** Continue on `PASS`. For `REVISE`, send actionable findings back to the author, then freeze a new candidate and use a fresh verifier session; default to at most two corrective rounds after the first verification. Report `IMPLEMENTATION_GAP` to the code owner without fixing production code in this workflow. Resolve missing inputs before retrying `BLOCKED`; for `NOT_APPLICABLE`, record the recommended alternative. Preserve the verdict and evidence links in the task record.

Preview each profile separately and run it with its own reviewed digest and task input, as shown above. You can also give the linked Markdown file and required inputs directly to a clean session without Agent Talk.

```sh
"$AT" compose --text @create-tla
"$AT" compose --text @verify-tla
```

Use the project's pinned checker task first (for example, TLC). If an approved tool is not allowed by the profile, use a reviewed manual selection with an appropriate runtime policy or report `BLOCKED`. The two prompts are stack-independent. Passing runs establish properties only for the explored model and bounds, not arbitrary implementation executions.

For the existing `verification/tla` component, the Rust [tla-checker](https://crates.io/crates/tla-checker) CLI uses this form:

```sh
tla --version
tla Model.tla --config Design.cfg --max-states 100000 --json
tla Model.tla --config Mutant.cfg --max-states 100000 --json
```

Replace the filenames and exploration limit with the approved profile. Check the named property, trace and exit code.
Use `--check-liveness` only with explicit temporal properties and fairness assumptions. Report unsupported or incomplete checks separately.

## Design references

We propose using Agent Skills as a source of **prompt text only**. For example, adapt review questions to the domain and [publish a Markdown prompt](#publish-a-prompt). We have no comparison showing that packaging the same instructions as a skill improves results in Agent Talk. No separate skill loader or format is proposed.

Compare the [workflow design choices](design.md#where-the-design-comes-from) with these prompt-specific adaptations.

| Reference                                                                                                                                                                                                                                                                     | Adopt                                                                   | Leave out                                                                                             |
| ----------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------- | ----------------------------------------------------------------------- | ----------------------------------------------------------------------------------------------------- |
| [Ponytail](https://github.com/DietrichGebert/ponytail/blob/c01848810e995f356b91dfcf5d1d24fa8c5dda67/AGENTS.md)                                                                                                                                                                | Check existing behavior and prefer the smallest complete change         | Harness setup and global installation                                                                 |
| [Planning](https://github.com/addyosmani/agent-skills/tree/57d90c8b288b6d87787e6451f24af6e095ef4488/skills/planning-and-task-breakdown)                                                                                                                                       | Small tasks with explicit dependencies and checks                       | Parallel dispatch and prescribed planning files                                                       |
| [Anthropic code-simplifier](https://github.com/anthropics/claude-plugins-official/blob/ceb9b72b4c4c20ad39efce780edd0aabe80ebce3/plugins/code-simplifier/agents/code-simplifier.md)                                                                                            | Prefer clear names and explicit control flow. Keep useful abstractions. | Language-specific conventions, harness-specific instructions, model selection and automatic execution |
| [Simplification](https://github.com/addyosmani/agent-skills/tree/57d90c8b288b6d87787e6451f24af6e095ef4488/skills/code-simplification) and [review](https://github.com/addyosmani/agent-skills/tree/57d90c8b288b6d87787e6451f24af6e095ef4488/skills/code-review-and-quality)   | Preserve behavior and check concrete risks                              | A mandatory separate reviewer for each concern                                                        |
| [Shipping](https://github.com/addyosmani/agent-skills/tree/57d90c8b288b6d87787e6451f24af6e095ef4488/skills/shipping-and-launch) and [debugging](https://github.com/addyosmani/agent-skills/tree/57d90c8b288b6d87787e6451f24af6e095ef4488/skills/debugging-and-error-recovery) | Recovery checks and evidence before repairs                             | A universal release procedure                                                                         |
| [Instrumentation](https://github.com/addyosmani/agent-skills/tree/57d90c8b288b6d87787e6451f24af6e095ef4488/skills/observability-and-instrumentation)                                                                                                                          | Define success before measuring it                                      | Raw session transcripts and vendor-specific event formats                                             |
