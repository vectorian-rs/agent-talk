# What should a coding task contain?

These notes explain how to divide a [specification into independently verifiable tasks](../contracts.md#execution-plan-and-tasks). The measurements concern v1 task rendering, not [task categories](../design.md#task-categories). See the [task schema](../../priv/schemas/task-v1.schema.json) and [rendered example](../../examples/checkout/ROOT-1.preview.md).

## One outcome, one fresh session, one independent check

During planning, ask: **What could a reviewer accept or reject without accepting anything else?** Keep the change, focused tests and necessary documentation together. Split when the output, authority or evidence changes. A task may touch several files. Several cases can establish one behavior.

For example, split the [checkout identity requirement](../mvp-spec.md#project-discovery) like this:

| Task                                          | Observable result                                                                                 | Required earlier outputs        |
| --------------------------------------------- | ------------------------------------------------------------------------------------------------- | ------------------------------- |
| [ROOT-1](../../examples/checkout/ROOT-1.json) | A CLI caller derives the same identity from the root and a subdirectory, or gets a local refusal. | None                            |
| [ROOT-2](../../examples/checkout/ROOT-2.json) | The server resolves only the registered ID and checkout pair.                                     | None                            |
| [ROOT-3](../../examples/checkout/ROOT-3.json) | A read-only reviewer reports whether the two implementations agree, citing both revisions.        | Both changes and their evidence |

The first two can be **designed independently** because the wire format is agreed up front, including lowercase hex in this example. If the server requires the client's actual implementation as input, add that dependency. Independent inputs do not guarantee safe concurrent writes. The review does not replace an end-to-end status test, approve a merge or trigger another run.

## Three required fields, two optional hints

| Field                    | What the planner writes                                                                                                        |
| ------------------------ | ------------------------------------------------------------------------------------------------------------------------------ |
| `objective`              | One change or artifact, including why it matters if not obvious.                                                               |
| `acceptance`             | Observable conditions. Include a refusal or preserved behavior where relevant.                                                 |
| `check`                  | How someone else could distinguish success from failure and what evidence to return. Prose, never an executable command field. |
| `context` (optional)     | Ordered starting files in the reviewed source tree. No pasted code.                                                            |
| `constraints` (optional) | Specific exclusions, invariants or reasons to stop. Omit generic advice.                                                       |

For example, “handle invalid checkouts” leaves the behavior open. “When another checkout copies the registered ID, the server refuses the request without revealing the registered path” is a criterion. “Swap two registered IDs and digests; report both refusals” is a check. A passing schema cannot tell whether that test would catch the defect.

Keep the feature rationale in its spec. Put reusable style and methods in catalog prompts, project conventions in `AGENTS.md`, and only task-specific facts in the description. If `check` has to explain two unrelated deliverables, split the task rather than adding fields.

## Where Precise Context fits

Use it to **find the starting points during planning**. Inspect the tree, then signatures, then the relevant code. Commit the selected paths, not the search transcript. A GitHub issue can link to the reviewed task; don't maintain a second XML copy.

| Original component    | Proposed handling                                                                             |
| --------------------- | --------------------------------------------------------------------------------------------- |
| Instructions          | Render the structured description last.                                                       |
| Tree and codemaps     | Planner navigation aids. Generate on demand if useful.                                        |
| Full files and slices | Read from the bound revision as needed. Line numbers drift. Do not copy files into Git twice. |
| Role and style        | Choose existing prompts and applicable project instructions once.                             |

A path is a hint, not a permission or a guarantee the model has seen its contents. A session without read access needs the necessary facts in the description or an approved, bound input. Refuse an unsatisfied input rather than silently granting reads. For a future slice feature, bind the source blob, selector and extractor version, set a byte budget and reject stale selections.

### Local size check

For ROOT-1 at `2e69f9a`, the three path bullets cost **24 tokens**. Reading all three files up front costs **6,712 tokens** (sum of file bodies). The discovery section alone is 180 tokens excluding its heading. The CLI file is 1,340 tokens; a rough index of its single-line function heads is 151. Counts use `o200k_base`; the [whole sample preview](../../examples/checkout/ROOT-1.preview.md) is 292 tokens without harness instructions or runtime bindings.

These are input sizes, **not** savings over an entire run. An agent may subsequently read the same files or spend extra calls finding them. Compare paths only against paths plus curated excerpts on the same revisions, harness, model and permissions. Judge independent acceptance first, then total tokens, time and missed context. Add a richer mode only if it wins that comparison.

## Format and validation

Use **JSON with JSON Schema 2020-12** for generated tasks. Keep the small human-written `agent-talk.toml` for project identity. Support one task syntax, not two.

- JSON already flows through the API and preview fixtures. [JSON Schema](https://json-schema.org/draft/2020-12/json-schema-validation) can reject unknown fields, missing values, blank prose, repeated list entries and invalid selector shapes. Do not depend on a model provider implementing the [whole dialect](https://developers.openai.com/api/docs/guides/structured-outputs/).
- [TOML](https://toml.io/en/v1.0.0) is pleasant for handwritten multiline text. It can produce the same data, but adds a conversion boundary. Check dialects: [Taplo's validation guide](https://taplo.tamasfe.dev/cli/usage/validation.html) documents Draft 4, not the `prefixItems` used here.
- [Dhall](https://dhall-lang.org/) offers types, normalization and semantic hashes. We don't need functions or imports to represent a finished task. If a planner uses it privately, review the exported JSON.

Proposed checks, in order:

1. **Parse and validate.** Bound input size, reject duplicate JSON keys before schema validation and select a bundled schema by version. Never fetch a schema specified by a task. Validate the entire set, not just the requested ID.
2. **Resolve.** Require unique IDs, known targets and valid earlier dependencies. Check named files against the pinned Git tree, not the ambient filesystem. Reject missing files, symlinks and paths outside the checkout. Resolve actual catalog entries and compatible method combinations. A regex is not a filesystem or catalog check.
3. **Review and authorize.** A human checks scope, missing decisions and whether evidence covers acceptance. The server must match the requested harness, model alias and tool set to an allowed profile. No silent fallback. `tools: []` means no tools. `tooling/git` is advice, not permission. The example targets and aliases are illustrative, not registrations.

**Compatibility decision:** today's [plan resolver](../../lib/agent_talk/plan.ex) derives stacks from the target and uses `tools` for guidance. This proposal makes the planner expand guidance into explicit `prompts` and reserves `tools` for requested capabilities. Do not reinterpret old plans or append stacks twice. The [v1 reader](../../lib/agent_talk/task_definition.ex) is separate.

## Reproducibility boundary

- **Git:** one `.agent-talk/tasks/<id>.json` per task. The planning session proposes an ordered list of IDs for review. Validate earlier references in that order. Never infer the active plan from a directory scan, file names or timestamps.
- **SQLite:** explicitly activate that ordered set at a reviewed commit as one immutable plan revision. A merge neither activates work nor changes progress. Bind each dependency to a specific attempt, output and evidence, not the latest retry. Keep approvals, progress and review decisions out of task files.
- **Server:** pin the source, spec, settings, catalog, effective instruction files in load order, profile, model resolution, dependency bindings and renderer. Recheck them at admission. Keep [prompt identity, private task identity and approval](../mvp-spec.md#requests) separate. Never include a task's own commit hash in its tracked contents.
- **Renderer:** use the catalog's base-first composition, include project instructions once, then resolved input references, then the selected description. Render `objective`, `context`, `constraints`, `acceptance`, `check` in that order; omit absent sections. Use UTF-8, LF and one final newline. Ignore object key order, preserve array order. [RFC 8785](https://www.rfc-editor.org/rfc/rfc8785.txt) is an option for canonical identity bytes, not a Markdown renderer.

Identical **resolved inputs** should give identical application-produced bytes. The same task file alone cannot freeze a moving model alias, a changed repository or harness-injected context. For stable result structure, validate a separate report such as `{ "summary": "…", "evidence": ["…"], "untested": [] }`. Invalid reports are incomplete, not passes. Model answers can differ; review remains independent.

### Prototype checks

In a scratch test, all three examples validated against the draft. The schema rejected 38 malformed variants; separate ordered-plan checks rejected duplicate IDs, self, unknown and forward references. The existing composer resolved and replayed all three prompt selections. Reversing JSON object keys and parsing equivalent TOML tables produced identical preview bytes for each task. This tested the data and rendering proposal, not execution, policy enforcement or model performance.

## Evidence behind the choices

| Source                                                                                                                                                                                                                                                                      | What to borrow or question                                                                                                                                                                                               |
| --------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------- | ------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------ |
| [GitHub Spec Kit](https://github.com/github/spec-kit/blob/ef49c03881f773da55019f50bc41156a6334ec43/templates/tasks-template.md), [OpenSpec](https://github.com/Fission-AI/OpenSpec/blob/3a369962f6b0345c59a553a38c7d1fe4ffe85aa0/schemas/spec-driven/schema.yaml#L219-L229) | Independent story checks, paths and dependencies. OpenSpec pairs verification with each session-sized change. Don't copy mutable progress checkboxes into task files.                                                    |
| [Kiro](https://kiro.dev/docs/specs/feature-specs/), [EARS](https://alistairmavin.com/ears/), [GitHub Copilot](https://docs.github.com/en/copilot/tutorials/coding-agent/get-the-best-results)                                                                               | Write trigger and observable response in plain English. File hints are useful, not mandatory.                                                                                                                            |
| [Task Master](https://github.com/eyaltoledano/claude-task-master/blob/main/src/schemas/parse-prd.js), [Harbor](https://harborframework.com/docs/tasks)                                                                                                                      | Keep dependencies and test strategy. Distinguish the definition, trial and verifier; avoid a mutable tracker inside the definition.                                                                                      |
| [SWE-bench](https://www.swebench.com/SWE-bench/guides/datasets/), [Verified review](https://openai.com/index/introducing-swe-bench-verified/), [agent evals](https://www.anthropic.com/engineering/demystifying-evals-for-ai-agents)                                        | Pin the starting revision. Check the desired change and regressions. Underspecified issues and tests that reject valid alternative solutions are separate failure modes.                                                 |
| [Incremental sessions](https://www.anthropic.com/engineering/effective-harnesses-for-long-running-agents), [METR time horizons](https://arxiv.org/abs/2503.14499)                                                                                                           | Limit each session to a coherent result. Neither source establishes a universal minutes, lines or file-count threshold.                                                                                                  |
| [Agentless](https://arxiv.org/abs/2407.01489), [Aider maps](https://aider.chat/docs/repomap.html), [context engineering](https://www.anthropic.com/engineering/effective-context-engineering-for-ai-agents)                                                                 | Tree → declarations → local code is useful for localization. Budget maps; retrieve details on demand. No universal 10× claim.                                                                                            |
| [Evaluating AGENTS.md](https://arxiv.org/abs/2602.11988), [Impact of AGENTS.md](https://arxiv.org/abs/2601.20404), [SkillsBench](https://arxiv.org/abs/2602.12670)                                                                                                          | Mixed evidence: higher average inference cost without consistent success gains in one study; lower median runtime and output tokens in another. Focused skill bundles did well in a separate benchmark. Measure locally. |
