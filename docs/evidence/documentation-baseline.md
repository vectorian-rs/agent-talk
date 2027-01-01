# Documentation baseline

At `e8052cc105eff5b7f0cd83166dd9b4e56ad16a97`, the five Markdown pages under `docs/` contained **3,316 source words** and **2,144 prose words**. This is the starting point for the documentation review, not a quality score.

## Scope and method

Measured on 2027-01-01 UTC with Bun 1.3.10 and the [documentation scripts](../../scripts/docs/) before changing any page. The counts exclude root files, planning inputs, prompts, examples, SVGs and all other files outside `docs/**/*.md`. See the [count definitions](../reference/documentation.md#read-the-counts).

| Page | Lines | Source words | Prose words |
| --- | ---: | ---: | ---: |
| `docs/README.md` | 54 | 399 | 366 |
| `docs/concepts.md` | 116 | 892 | 522 |
| `docs/gepa.md` | 26 | 367 | 344 |
| `docs/instrumentation.md` | 47 | 784 | 402 |
| `docs/plans.md` | 70 | 874 | 510 |
| **Total** | **313** | **3,316** | **2,144** |

The structural check also read the three root Markdown files. It found one error (a second H1 in `AGENTS.md`) and four review items: neither README led to `docs/gepa.md`, and three license paragraphs repeated in `LICENSE.md`. Keep the required notices.

## Interpretation

Concepts and execution plans together account for more than half the source words. Their tables and examples matter even where the prose count excludes them. Neither count tells a reader that the CLI and API examples in the plan document are proposed interfaces rather than verified commands.

This baseline measures neither human comprehension nor agent task performance.

## Reproduction

Run `mise run docs-compare -- e8052cc105eff5b7f0cd83166dd9b4e56ad16a97` from the repository root with the scripts present. Read the **before** row. To cross-check each page, pipe its Git contents to `wc`, for example `git show e8052cc:docs/plans.md | wc -lw`. Add the page counts separately. For later rewrites, compare with the parent of each change so unrelated additions do not count against it.
