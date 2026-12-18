# What should we measure when coding agents do the work?

A faster answer can cost more to verify. A better prompt for one model can make another model worse. The unit we want to compare is **the cost of meeting the same requirement**, including failed attempts, human review and corrections.

This is a focused review, not a systematic survey. We searched OpenAlex and Hugging Face Papers for work on AI slop, code review, task verification, instructions, skills, models and harnesses. We grouped the studies around seven project decisions. Links identify the paper versions we read. Some are preprints. None evaluated Agent Talk.

## What the evidence says

### 1. Who pays for poor output?

[Baltes, Cheong and Treude, “An Endless Stream of AI Slop”](https://arxiv.org/abs/2603.27249v4) analyzed 1,154 Reddit and Hacker News posts. Developers described time spent checking plausible but unreliable contributions, loss of trust and damage to shared code and documentation. The authors selected discussions that explicitly mentioned AI slop. This is evidence of reported problems, not an estimate of defect rates or hours lost.

**Project decision:** Do not reward the number of patches an agent submits. Check whether reviewers spend less time reaching the same standard. Record why a reviewer requested changes.

### 2. Can we trust a passing test suite?

[MergeReady-Bench](https://arxiv.org/abs/2612.02506v1) ran six agent configurations three times on 50 tasks. Of 900 attempts, 400 passed the required tests. Only 172 also passed repository checks and received no change requests from a model acting as a reviewer. Of the 400, 178 passed repository checks but received only minor requests. The cutoff matters. This is not a human rejection rate, and the difference is not a count of bugs.

**Project decision:** Keep command status, the agent’s report and independent assessment separate. In the sign-in example, repeat the check with a scanner. Do not equate missing evidence with a demonstrated failure.

### 3. Should we add more instructions?

[Evaluating AGENTS.md](https://arxiv.org/abs/2602.11988v3), Tables 2–3, compared coding agents on Python repositories. Adding model-generated repository instructions increased mean execution cost by 20% on SWE-bench and 23% on CTXBench. The authors found no statistically significant change in resolution rates versus no file. Developer-written files performed better than generated files on the same repository benchmark.

A different study, [On the Impact of AGENTS.md Files](https://arxiv.org/abs/2601.20404v2), reported 28.64% lower median runtime across 124 pull request tasks in ten repositories. It did not establish equivalent correctness. Runtime and cost per correct result answer different questions.

[Which Prompting Technique Should I Use?](https://arxiv.org/abs/2506.05614v1) compared 14 techniques on ten software engineering tasks with four models. No technique consistently won. These were task-level comparisons, not complete software projects.

**Project decision:** Keep required project rules fixed. Test optional guidance separately for planning, implementation and review. Do not remove a permission boundary to save tokens.

### 4. Should we make a skill available to every agent?

[SkillsBench](https://arxiv.org/abs/2602.12670v4), Table 2, compared 18 model and harness combinations on 87 tasks across eight domains. With task-specific curated skills, the average pass rate rose from 33.9% to 50.5%. Gains ranged from 4.1 to 25.7 percentage points across configurations. This was not a coding-only benchmark.

[How Well Do Agentic Skills Work in the Wild?](https://arxiv.org/abs/2604.04323v1) found that gains shrank when agents had to find relevant skills among many alternatives. Supplying the right skill and asking the agent to find it are different experiments.

**Project decision:** Compare no optional skill, one reviewed skill and selection from a catalog. Record which version was available and, when observable, which one the agent loaded. Do not infer use from availability.

### 5. Should a new model use the current harness?

[Freehand](https://arxiv.org/abs/2612.02442v2) ([Microsoft repository](https://github.com/microsoft/FreeHand)), Table 2 and Figure 5, compared a minimal harness with vendor harnesses. Across 11 settings with the authors’ frontier models, Freehand averaged 5.1 percentage points higher scores and 45% lower execution cost at common list prices. On Terminal-Bench 4 the direction reversed for all three lower-tier models: the vendor harnesses led by 5.1–6.7 points.

Freehand exposed one `bash` tool. On Terminal-Bench 4 another shell-only harness, mini-swe-agent, scored 53.7% against Freehand’s 57.1% (p. 9). The harnesses also differed in instructions and timeouts. Tool count alone does not explain the result. The price comparison excludes human review. Freehand itself does not provide a sandbox.

**Project decision:** Test the model and harness together. Keep the same external permissions, isolation and budget. A simpler harness must not gain access to more resources merely to make the comparison possible.

### 6. Is the prompt the right thing to change?

[Agentic Harness Engineering](https://arxiv.org/abs/2604.25850v5), Table 3, changed the components of a harness on 89 Terminal-Bench 2 tasks. The starting system scored 69.7%. Swapping only the system prompt scored 67.4%. Swapping only the tools scored 73.0%. The full revised system scored 77.0%. The researchers optimized on this benchmark. On a separate set of 500 SWE-bench Verified tasks, the starting and revised systems scored 75.2% and 75.6% respectively (Table 2).

**Project decision:** Investigate the failed step before rewriting a prompt. If the agent repeatedly cannot run the correct test, compare tool configurations. If it never considers the scanner, compare planning instructions. Neither this study nor Freehand establishes a universal winner for harness complexity.

### 7. Is a prompt improvement real?

[Skill Issue](https://arxiv.org/abs/2609.12742v1), Table 1 and §6, used GEPA to revise repository guidance on three Kotlin projects. The average improvement was 4.9 points on a paired score, not a 4.9-point increase in tasks solved. With only 20–26 held-out tasks per project, the authors could not distinguish the gain from run-to-run variation.

**Project decision:** Keep the original instructions. Evaluate candidates on cases the optimizer never sees. Report uncertainty, regressions and the cost of the optimization itself. An inconclusive result is a reason to keep the current version.

## What to test beyond prompts

### Measure tool failures before changing the tools

Start with a pilot of 20–50 representative tasks from our own work, including failures. This is a starting point for finding problems, not a sample size that establishes an improvement. Reserve some tasks before inspecting failures. Keep the starting revision, model, permissions, budget and acceptance checks fixed for each pair of runs.

| Question | What to count |
| --- | --- |
| Did the call fail? | Divide failed calls by calls with a known outcome. Group failures by invalid input, missing path, rejected edit or timeout. A test that correctly reports a defect is not a tool failure. Report missing outcomes separately. |
| Was the tool a poor choice? | Review a sample against the tools available at that step. Count avoidable calls out of reviewed calls. Reading through a shell is not inherently wrong. A text search and a symbol lookup answer different questions. |
| Did the agent get stuck? | Flag three consecutive failures with the same tool, equivalent inputs and the same error in unchanged state. Count each run once. Three is a review threshold, not a proven cutoff. |
| What did success cost? | Report calls and tokens separately per verified task. Include failed attempts in both totals. Report coverage, time and reviewer effort. If none pass, report totals only. |
| What reached the model? | Separate bytes produced, bytes returned after filtering and tool-result tokens present in each model request. Count the last only when observable. A result can be omitted, summarized or sent again. |

[Agent Talk’s measurements](../instrumentation.md#would-a-new-tool-save-work) cannot establish that two calls had identical inputs or why the agent chose a tool. Use approved local observation or reproduce the sequence on a test repository. Keep only counts and reviewed categories, not transcripts, arguments, paths or tool results. Mark unobservable values unknown.

### Give each task only the tools it needs

[Vercel removed most of its agent’s specialized tools](https://vercel.com/blog/we-removed-80-percent-of-our-agents-tools). Its replacement used a sandbox and well-documented files. It took fewer steps on five internal data queries. The team changed more than the tool count. One shell can also expose more capabilities than several narrow tools.

Start with no tools for a plan based on supplied facts. For a code search, offer only approved read and search operations. Do not give the agent edit or release access. Compare a small selection with a larger one under the same permissions. Count wrong tool choices, missing capabilities and failed tasks. A prompt cannot enforce these limits.

For a large catalog, compare loading all definitions with keeping common tools visible and finding the rest on demand. [Anthropic’s Tool Search tests](https://www.anthropic.com/engineering/advanced-tool-use) reported higher accuracy on internal MCP evaluations with large catalogs. Measure definition tokens saved against extra discovery calls, latency and missed tools. Check what the harness actually sends. MCP alone does not specify which definitions the model sees.

### Make each call easier to recover from

Suppose an edit fails three times. Before replacing the editor, test whether the agent can tell why the first call failed. [Anthropic’s tool design guide](https://www.anthropic.com/engineering/writing-tools-for-agents) recommends actionable errors, precise descriptions and bounded responses. Try [controlled English](https://www.asd-ste100.org/) to remove ambiguity. Test the wording against the same examples rather than assuming it prevents retries.

| Change one thing | Example | Check for regressions |
| --- | --- | --- |
| Explain the failure | Instead of “Edit failed”, return “Two matches at lines 42 and 86. Nothing changed. Read the surrounding lines and include a unique anchor.” Report only facts the tool checked. | Did the next call fix the problem? Did it edit the right location? |
| Clarify the description | “Use `read` for a known workspace file. Use `search` to find text. Paths are workspace-relative. Lines start at 1. Example: `read(path='src/util.ts', offset=38, limit=13)`.” | Test confusing alternatives and invalid inputs. Count extra definition tokens. |
| Limit output | Show the first and last lines, preserve original line numbers, state what was omitted and give a valid next offset. Remove progress bars, not distinct warnings. | Count follow-up reads and errors missed in the omitted section. |
| Accept harmless variations | Map an unambiguous parameter alias before validation. For an indentation mismatch, suggest a location rather than silently changing the match. | Reject conflicting inputs, stale or ambiguous edits and paths that escape the workspace. Never infer permission for a destructive action. |
| Return scoped checks | After an edit, include bounded diagnostics from an authorized check. Label errors “new” only with a comparable pre-edit result. Distinguish a failed check from one that did not run. | Compare time to correction against check latency and extra output. Keep independent verification separate. |

**Test edit formats per model version.** [OpenAI’s GPT-5.1 guide](https://developers.openai.com/cookbook/examples/gpt-5/gpt-5-1_prompting_guide/) reports a 35% reduction in the `apply_patch` failure rate with its named tool. That result does not compare patches with string replacement. [Anthropic’s editor contract](https://platform.claude.com/docs/en/agents-and-tools/tool-use/text-editor-tool) requires one exact match for `str_replace`.

[OpenCode v1.2.27 selects tools by model ID](https://github.com/anomalyco/opencode/blob/v1.2.27/packages/opencode/src/tool/registry.ts#L149-L152), [selects prompts](https://github.com/anomalyco/opencode/blob/v1.2.27/packages/opencode/src/session/system.ts#L23-L27) and [returns diagnostics after edits](https://github.com/anomalyco/opencode/blob/v1.2.27/packages/opencode/src/tool/edit.ts#L145-L156). These examples do not establish how every model was trained. Compare both rejected edits and incorrect edits that applied successfully.

### Make each call faster or more useful

- **Speed.** Try `fd` to find files and `rg` to search their contents. Compare the same search scope and matches, including ignore rules. Consider a custom tool in Rust, Zig or C++ only if measurements show a delay worth fixing. Measure the whole task, not just the executable.
- **Precision.** [Can Bölük’s Hashline experiment](https://stencil.so/blog/the-harness-problem) changed the edit interface on generated bug fixes. A result such as `2:f1` identifies line 2 and includes a short hash of its content. Use the file and line number to distinguish rows in one snapshot. The hash alone is not unique. Test whether rejecting mismatched anchors reduces incorrect edits, repeated reads and output tokens. Include concurrent changes and repeated lines.
- **Fewer calls.** Use [observed call sequences](../instrumentation.md#would-a-new-tool-save-work) to find repeated work. If a single lookup can replace several searches, compare it with the simpler tools. Include extra output, maintenance and failures. Do not add a tool to every task because it helped one.

The [prompt catalog](../prompts.md) includes guidance for `fd`, `rg` and Hashline. It does not supply the tools or grant permission to run them.

### Change what the agent sees and how it works

- **Context.** Compare relevant file paths, a short index of functions and direct access to selected source. Keep mandatory project rules fixed. Measure what the agent reads, what it misses and how often it has to search again.
- **Engineering methods.** [Ponytail](https://ponytail.dev/) asks whether existing behavior or a standard tool already solves the problem. Compare the same task with and without [our reusable guidance](../../prompts/base/8843e07b0273-ponytail.md). For sign-in, check whether the agent reuses the session check. Compare unnecessary dependencies, defects and review time, not just lines added.
- **Agents and harnesses.** [Philipp Schmid’s harness article](https://www.philschmid.de/agent-harness-2026) argues for replaceable components. [AgentsPulse’s harness review](https://agentspulse.github.io/tutorials/unhobbling-agent-harnesses/) distinguishes unnecessary steps from safeguards. Try removing one redundant handoff or repeated lookup at a time. Repeat for each model version. Keep independent verification, permission checks and stale-edit protection.
- **Learning from attempts.** The [AgentsPulse review of self-evolving agents](https://agentspulse.github.io/tutorials/self-evolving-agents-review-en/) asks what changes persist after feedback. For Agent Talk, propose one versioned change to a tool, prompt or working method. Test it on unseen tasks. Keep the previous version available. Only the owner can approve adoption. Logs do not authorize an agent to change its own rules.

### Retest the change on unseen tasks

[Harness²](https://arxiv.org/abs/2610.14224v1) proposes changes, runs candidates on the same task under matched conditions and combines useful changes. The authors explicitly distinguish this comparison from verifying correctness. A change that repairs one example may fail elsewhere.

For Agent Talk, group failures by cause. Propose one versioned change and reproduce the original failure. Then use the [paired comparison below](#a-comparison-agent-talk-should-support) on the reserved tasks. Reject changes that hide failures or weaken a check, even if they reduce retries. The owner chooses which trials to run and whether to adopt a change. Do not retry tasks or change the harness automatically.

## The rebuild test

Can we rebuild our current system with Agent Talk in less time and at lower total cost? This is a proposed product test, not a result.

1. **Fix the scope.** Identify the original release. Record the required behavior, security boundaries, performance limits and independent checks before rebuilding. Run the checks on the original. Resolve gaps explicitly rather than weakening a check for either version.
2. **Rebuild and verify.** Use Agent Talk to plan, implement and review the same features. Record what the team could reuse. Have independent reviewers apply the same checks to both versions. Compare behavior, not whether the code looks the same.
3. **Compare delivery.** Measure elapsed time from agreed requirements to independent acceptance. Count human hours at agreed rates, model charges, tools and infrastructure. Include setup, planning, every attempt, review, corrections and verification. Report missing costs as unknown. Compare defects found after acceptance over the same observation period.
4. **Account for prior knowledge.** A rebuild benefits from known requirements and earlier design decisions. A historical comparison alone cannot isolate Agent Talk’s effect. Repeat representative features with and without Agent Talk from the same starting revision, with the same information, model, budgets and checks. Use separate sessions and vary the order.

**Decision:** Require all agreed checks to pass. Claim a delivery improvement only if both elapsed time and total cost fall. Report a trade-off if only one falls. If historical records are incomplete, report the matched feature results separately. Do not extrapolate them to the entire rebuild.

## A comparison Agent Talk should support

Suppose a provider releases a new model while a second vendor releases a new harness. Should we change either for sign-in work?

1. **Freeze the work.** Select reviewed tasks, source revisions, starting data, permissions, time limits and independent checks. Include allowed and denied behavior. Reserve separate cases for the final comparison. Give the optimizer no access to those cases or their feedback.
2. **Record the baseline.** Identify the provider, exact model version when available, model settings, harness and tool versions, prompt versions, skills and effective project instructions. Record the date. If a provider exposes only a moving alias, mark the underlying version unknown.
3. **Change one factor.** Run each compatible model with the same harness. Then compare harnesses with the model fixed. If both combinations are available, test both models on both harnesses. If a vendor bundles them, report a comparison of complete systems. Do not credit one component for the difference.
4. **Repeat under the same conditions.** Use fresh sessions, alternate the order and record every attempt. Set the budget and number of repetitions before starting. Compare the same tasks in pairs. Separate confirmed failures, interrupted runs and missing evidence. Report how many outcomes reviewers assessed.
5. **Count the whole cost.** Report verified tasks out of all assigned tasks, time to verification, reviewer minutes, failed attempts, rework and provider charges. Divide total measured spend across all attempts by the number of verified tasks. If none pass, report spend and zero verified tasks, not a unit cost. Keep unknown costs unknown. Report labor separately unless an agreed rate is available.
6. **Repeat over time.** Retest the baseline alongside the candidate when possible. Keep historical prices and usage separate so a price cut is not mistaken for improved efficiency. If the old model is unavailable, label the comparison historical. Keep new project tasks separate from the fixed comparison set.
7. **Decide.** Reject a candidate that violates a required check. If two approaches meet the same requirements, compare total cost and time, including corrections. Record which tasks improved or regressed. The owner decides whether to adopt the change.

These are proposed experiments, not automatic workflows. The [current hub](../hub.md#current-limits) records attempt metadata and optional usage summaries. It does not measure reviewer time, retain command output or guarantee the model’s exact input. See the [instrumentation limits](../instrumentation.md#input-identity), [planned evidence records](../mvp-spec.md#r3-keep-local-evidence-for-verification-and-gepa) and [GEPA trial](../gepa.md).
