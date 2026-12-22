# Agent Talk README comparison

**Author self-review, not a reader study.** I applied the [README review prompt v1](readme-review.md) to three complete Git snapshots. I knew their order. No independent judge or user tested them. Scores count checks, not the probability that a reader will understand the product.

**Reader:** A developer who has asked a coding agent to change code. They know basic web development but have never used Agent Talk.

**Historical brief** (see [current capabilities](../../README.md#what-works-today)): Agent Talk aims to manage software projects from idea to verified release. It should make work understandable across conversations and measure which approaches produce reliable results at what cost. Today it can preview tasks, compose instructions, track local commands and record assessments. It cannot run a plan. The operator controls execution and release.

## First readings

### Original — `05c2579` (main after PR #35)

- **Why?** “Add sign-in” is too broad to check at once. I can check access to the account page separately.
- **What changes?** I can preview instructions and record commands. How these actions manage a whole project is not explained.
- **How do I know?** A successful command is insufficient. The page names Acceptance and Check but does not show how to test access.
- **First gap:** “preview AUTH-1” (line 9). I cannot tell whether this is the access rule, an example name or a file. The command repeats it.
- **Keep:** The distinction between expected behavior and proof. **Change:** Explain the project goal. Show the access test before the command.

### First revision — `4a5f89c`

- **Why?** I want working software that meets agreed requirements. Why managing it in a conversation falls short is not explained.
- **What changes?** I define requirements, agents implement them and I review the evidence. Agent Talk previews instructions and records attempts.
- **How do I know?** Try the same link twice. Only the first use should sign me in.
- **First gap:** “preview AUTH-1” (line 17). Nothing connects that name to the one-use rule. The example changes subject without warning.
- **Keep:** The explicit project goal. **Change:** Show a failure that motivates the process. Explain a task before asking me to select one.

### New revision — `506e244`

- **Why?** I need to resume a project without reconstructing the decisions from old conversations.
- **What changes?** I separate opening the link from confirming sign-in. Agent Talk can preview the instructions for each task and record a reviewer’s decision for a run.
- **How do I know?** Open the link in two browsers. Neither should sign in. Confirm in both. Only the first should gain access. Repeat with an email scanner after deployment.
- **First gap:** “keep the plan, decisions and test results together” (line 15) describes a goal. The page never shows what I can recover today when I return to this project.
- **Keep:** The scanner example. **Change:** Show which part of this example Agent Talk records. Explain what I must keep separately to resume work.

## Scorecard

Each cell lists the tests passed in the [rubric](readme-review.md#rubric): **A** or **B** earns one point, **AB** earns two, and **–** earns none. Numbers refer to README lines at that revision.

| Criterion              | Original                                            | First revision                                                 | New revision                                                  |
| ---------------------- | --------------------------------------------------- | -------------------------------------------------------------- | ------------------------------------------------------------- |
| Need                   | A · 5: broad request, no consequence                | – · 3–11: goals, no concrete problem                           | AB · 9–15, 23: lost context and a failed sign-in              |
| Purpose                | – · 3: task assistance, no project goal             | AB · 3–5: project, roles and outcome                           | AB · 3–15: product, reader and desired outcome                |
| Product contribution   | A · 23: preview, no link to splitting work          | A · 31: preview, no reason to switch                           | A · 66–69: features listed, no example of resuming work       |
| Order                  | A · 5–15: problem first, preview before explanation | B · 5–20: approach first, no problem stated                    | AB · 5–33: need, example, then method                         |
| Concepts               | A · 5–12: small change illustrated, ID unexplained  | – · 11–20: neither task nor ID explained                       | AB · 7, 33–40: agent, specification, plan and task in context |
| Example                | A · 5: sign-in to access rule, no failure story     | – · 13: reuse check alone, no design decision or failure story | AB · 19–40: scanner changes how sign-in works                 |
| Self-sufficiency       | B · 3, 17: user decides, workflow elsewhere         | AB · 5–11: steps and decisions                                 | AB · 31–52, 71: complete workflow and authority               |
| Evidence               | – · 15, 26–28: labels and exit status, no method    | A · 10–13: reuse check, no cost of rework                      | AB · 39–40, 56–60: browser checks and cost of corrections     |
| Scope                  | AB · 28–30: local execution, preview only           | AB · 27–38: current limits and no automatic deployment         | AB · 62–71: current features and explicit limit               |
| Language and next step | AB · 7–17: direct prose and preview output          | AB · 15–25: clear preview and reading instructions             | AB · 66–73: direct verbs and a named walkthrough              |
| **Total**              | **10/20**                                           | **11/20**                                                      | **19/20**                                                     |

No capability claim contradicted the brief. The first revision gained a goal but lost the original’s concrete example of splitting work. The new revision restores it. It also moves the runnable command out of the README. This improves the introduction but adds a click for a returning user who wants the command.

**Most useful next test:** Give a new reader only the latest README. Ask, “You come back next week. Where do you find the sign-in decision, the command result and the actual test output?” Check whether they can distinguish the project’s records from what Agent Talk stores today.
