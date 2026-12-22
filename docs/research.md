### 1. Who pays for poor output?

[Baltes, Cheong and Treude, “An Endless Stream of AI Slop”](https://arxiv.org/abs/2603.27249v4) analyzed 1,154 Reddit and Hacker News posts. Developers described time spent checking plausible but unreliable contributions, loss of trust and damage to shared code and documentation. The authors selected discussions that explicitly mentioned AI slop. This is evidence of reported problems, not an estimate of defect rates or hours lost.

**Project decision:** Do not reward the number of patches an agent submits. Check whether reviewers spend less time reaching the same standard. Record why a reviewer requested changes.

### 2. Can we trust a passing test suite?

[MergeReady-Bench](https://arxiv.org/abs/2612.02506v1) ran six agent configurations three times on 50 tasks. Of 900 attempts, 400 passed the required tests. Only 172 also passed repository checks and received no change requests from a model acting as a reviewer. Of the 400, 178 passed repository checks but received only minor requests. The cutoff matters. This is not a human rejection rate, and the difference is not a count of bugs.

**Project decision:** Keep command status, the agent’s report and independent review separate. In the sign-in example, repeat the check with a scanner. Do not equate missing evidence with a demonstrated failure.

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
