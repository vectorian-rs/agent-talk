# Documentation review standard

A reader needs to know whether a statement describes a requirement, a configured choice or an observed result. Improve what the reader can understand and do without losing facts, examples or limits that affect a decision.

## Choose the review depth

- **Typo, broken link or minor correction:** check the corrected text or destination and run the [documentation checks](#measure-the-change). Stop here if the meaning has not changed.
- **New or substantially revised topic:** follow the full procedure below. For a new topic, record what readers could find before the addition.
- **Foundational concepts or execution instructions:** also trace a realistic task from the index to the relevant definitions and checks. Consider an independent review when a mistake could change what runs.

## Plan one topic

1. Name the reader, their main question and what they already know. Choose the [section](../README.md#where-to-look) by purpose, not by filename.
2. Record the starting revision and affected sections. List the required facts, relationships, steps and exceptions. Verify each against its [source](../README.md#which-source-to-trust). Record corrections separately.
3. Set questions and expected answers before editing. For example, use the [develop workflow](../concepts.md#how-we-use-the-loop): Which task follows implementation? Why does a failed backend check return to the backend rather than the frontend? Which task should the developer inspect before approving a retry in the [login example](../../examples/user-login/execution-plan.toml)?
4. Include a question the evidence cannot answer: Did this retry actually pass? A failure route is not an attempt record. Report missing evidence as unknown. Review the original first, across all affected pages. Use the same questions and expected answers for both versions. Identify unrelated changes and count transferred material at its destination.

## Write in increasing depth

- Write explanations in the order the reader needs the information. State the problem before the solution, the purpose before the mechanism, and the concept before the implementation.
- Start a product rationale with the problem stated in the source material. Explain its consequence, then the need, then the solution. Do not invent an incident to illustrate the problem.
- Before drafting, outline the reader's questions in order. Each paragraph answers one question and gives the reader the context for the next. Remove repetition, rhetorical questions and unsupported claims.
- Increase detail by section: product rationale → concepts → requirements → implementation → data model. Keep field names and storage details in the last two sections.

Answer the main question first. Introduce prerequisites, explain the mechanism, then show an example and its limits. Put a warning before the step it affects. Let readers stop once they have their answer.

Use concrete subjects, active verbs and consistent terms. Describe current behavior in the present tense. Give instructions as numbered steps. Use tables for comparisons and diagrams for relationships. Define a concept once and link to it. Keep measurements, interpretations and plans distinct.

## Review rubric

Record each criterion separately for human readers and agents. Cite the answers or actions. **Fail** if any required answer is wrong or missing, or a required constraint is violated. **Pass** only if all required checks for that criterion succeed. Otherwise record **Not tested**. Keep the author's self-review separate from independent results.

| Criterion | Human: evidence of a pass | Agent: evidence of a pass |
| --- | --- | --- |
| Accuracy | Explains the behavior using the correct values and units. | Selects commands and settings that match the repository. |
| Completeness | Identifies prerequisites, exceptions and limits. | Identifies affected files, checks and mandatory constraints. |
| Discoverability | Finds the current answer from the index. | Reaches current guidance from [AGENTS.md](../../AGENTS.md) without following obsolete instructions. |
| Clarity | Explains the mechanism in their own words without looking ahead for definitions. | States the required steps in order without adding unrelated work. |
| Application | Chooses the next action and explains why. | Proposes a safe procedure and a way to verify or reject the result. |
| Uncertainty | Distinguishes evidence from speculation. | Flags missing evidence instead of inventing a result. |

**Independent human review (optional):** Ask readers to answer the fixed questions using only the documents and their links. Record where they got stuck. Use different readers for each version. If a reader sees both, record the order and do not claim improvement.

**Agent probe (optional):** Define a realistic task, acceptable actions and constraints. Withhold the answer key. Ask for a plan starting from the task and AGENTS.md. Allow linked reading and source inspection. Run about three fresh sessions per version with the same model, tools and prompt. Report every run, including retries. One failed run fails the affected criterion unless you document a cause outside the documentation. Exclude such runs from the assessment, not the report. These trials can expose large defects, not prove improvement or successful execution.

## Measure the change

Run from the repository root with the same Bun version on both sides. The [baseline](../evidence/documentation-baseline.md) used Bun 1.3.10.

| Command | Result |
| --- | --- |
| `mise -C docs run verify` | Checks unstaged tracked changes under `docs/` for whitespace errors and parses its top-level SVGs as XML. |
| `mise run docs-check` | Runs the Bun tests, then checks root and `docs/` Markdown headings, local links and images. Reports unreachable docs and repeated paragraphs for review. |
| `mise run docs-metrics` | Counts working-tree Markdown under `docs/`, including non-ignored new pages. |
| `mise run docs-compare -- HEAD` | Compares the committed tree with the working tree. Replace `HEAD` with the parent of an already committed change. |

The checker expects one H1 and no skipped heading levels. It follows links from either README and flags repeated paragraphs of at least 12 words after whitespace normalization. It checks anchors only in the Markdown pages it parses. A valid link does not establish that the answer is correct.

### Read the counts

- **Pages, lines and words:** Markdown file count, physical lines and whitespace-separated source tokens, including markup. `archiveWords` is the subset under `docs/archive/`.
- **Prose:** words in rendered paragraphs and list items, including inline names but excluding headings, tables and code blocks. Link text counts, destinations do not.
- **Sentences:** English sentence segments. `mean` is prose words per sentence. `long` and `longPct` count sentences over 30 words and their percentage. `minutes` assumes 200 prose words per minute.
- **Saved:** before minus after. A negative result means growth. Moving text outside `docs/` looks like a saving. The per-page comparison can omit edits that leave both word counts unchanged.

These estimates cannot measure clarity. For an agent task, record the decision, missed constraints and corrections separately. Compare time or token use only when the task and conditions match.

### Check what automation misses

1. Inspect the complete diff, including staged and new files. Run `git diff --check --cached` after staging. For committed changes use `git diff --check BASE HEAD` with the actual base revision.
2. Follow changed links in the rendered pages, including external links, raw HTML and fragments outside the checked pages. Confirm the destination answers the question. Open changed diagrams and check labels, arrows and clipping against the text.
3. Trace any changed procedure from [AGENTS.md](../../AGENTS.md) without treating examples as assignments. Identify approvals, commands, manual checks and stop conditions. Verify against the current definitions before running anything. Do not start a live task to test a documentation link.
4. Untracked files can satisfy links. After committing, repeat both documentation checks in a clean checkout before merging. Report anything you could not verify.

## Accept or revise

Require a **fact inventory** and a labelled **self-review** in the PR for a full review. For each required fact, cite its source and where the rewrite preserves or corrects it. Verify commands, values and units. Answer the fixed questions against both versions and apply the rubric to the rewrite. The self-review must pass every applicable criterion. It does not establish independent comprehension or agent performance.

Run both documentation checks, review warnings and resolve conflicting definitions. Report revisions, findings and untested areas. Independent reviews may be **Not tested**. Fix any failures found and repeat the affected checks before accepting the rewrite.

Report before and after word counts for context only. Include archived pages and identify additions separately. Moving content into tables, images or other files does not reduce the work a reader must do.
