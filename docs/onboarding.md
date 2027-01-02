# Onboard a project

A new project may have an idea but no execution plan. An existing repository may
show how the software works without saying who needs it or what should change.
Start with one conversation. You can produce useful project documents before
installing Agent Talk or choosing how to run tasks.

## Start with one file

1. Open [Start or revisit a project](../prompts/plan/start-or-revisit-project-a5433d077dac.md).
   Download the raw Markdown or paste it into a fresh interactive agent session.
   You can commit the file in the target repository and adapt it over time.
2. Identify the target folder and give the agent one of the requests below.
3. Review the proposed changes before allowing writes. Stop at any stage and
   keep the decisions you want to carry forward.

**New project:** “I want to build something for people who … Help me define the
problem and first useful outcome. I haven't chosen a stack. Start with the idea.”

**Existing project:** “Read the project documentation and manifests. Show me what
you can establish about the stack and what you still need from me. Our next goal
is … Preserve existing decisions unless we agree to revise them.”

## Review the outputs

Choose a name for the idea. For `mvp`, the following paths are relative to the
project root. Another idea gets its own idea file, specification and plan folder.

| Decision | Artifact | What to check |
| --- | --- | --- |
| Who needs what? | `agent-talk/idea-mvp.md` | A concrete use case, success condition and exclusions. |
| What does the team already know? | `agent-talk/concepts.md` | Shared terms, business rules and constraints. |
| What runs where? | `agent-talk/stack.md` and optional `agent-talk/tooling.md` | Components, versions and actual checks, with missing decisions identified. |
| What must the system do? | `agent-talk/spec-mvp.md` | Stable requirement IDs and observable outcomes. Accept the exact draft before planning. |
| What can we deliver separately? | Feature list, then [candidate plans](plans.md#candidate-format) for `agent-talk/execution-plans/mvp/` | Coverage, prerequisites, blockers, permitted changes and acceptance checks. |

A feature can be infrastructure or performance work. For example, provisioning a
clean environment and meeting a latency target can be separate plans. If the
workload or target is unknown, record that decision as a blocker. Do not invent
a threshold to make the plan look complete.

## Keep a project-owned starter kit

Existing repositories may already use `prompts/` for other work. Leave those files
alone. Agent Talk publishes the following starter set in its own root `prompts/`,
versioned with the code and workflow definitions. The interactive introduction
above is a separate entry point. Copy only the listed set, not every prompt used
to develop Agent Talk itself.

| Folder | Starter prompts |
| --- | --- |
| `plan/` | [discover project](../prompts/plan/discover-project-e6cc731989cb.md), [define idea](../prompts/plan/define-idea-cbb7f910614b.md), [review idea](../prompts/plan/review-idea-d8b1ae8f8517.md), [write specification](../prompts/plan/write-specification-b8b1b2d3f71a.md), [review specification](../prompts/plan/review-specification-04ec45e0f3f2.md), [generate plans](../prompts/plan/generate-plans-8edbda4e2526.md), [review plans](../prompts/plan/review-plans-78ab96a9ae16.md) |
| `build/` | [implement code](../prompts/build/implement-code-a6db41373d03.md), [review code](../prompts/build/review-code-c3165d7bd6a4.md) |
| `docs/` | [write documentation](../prompts/docs/write-documentation-44a22e518528.md), [review documentation](../prompts/docs/review-documentation-bb67ecdd0faa.md) |
| `operator/` | [operate agent talk](../prompts/operator/operate-agent-talk-d7d5e18f8bf7.md) |

For managed onboarding, use one Agent Talk revision and record it in the target
project's initial commit. Preserve the paths below `prompts/` when copying into
`agent-talk/prompts/`. Put the project's task and workflow definitions under
`agent-talk/workflows/`. Point tasks at the local copies, recompute changed TOML
pins and inspect the resolved inputs before running anything. The current loader
still reads `agent-talk.toml` at the project root.

The project owns these copies. To customize a prompt, edit it locally, update its
filename with the first 12 hexadecimal characters of its SHA-256, then update the
task reference and definition pin together. Keep the project's changes in its
own Git history. An upgrade must not replace them. Adopt upstream changes by
explicit choice. Prefer new task inputs over new prompts when only the scope
changes, such as planning one feature rather than the whole specification.

Use `docs/` as a documentation convention, not a required location. Select the
project's actual paths in task inputs. If an authoritative stack guide already
exists, reference it instead of creating another copy. Selecting a source does
not grant write access to it or to its directory.

## Move from conversation to execution

The conversation creates no Agent Talk attempt. Without project definitions,
stop at a feature list. A list is useful for review but cannot authorize a task.

For managed work, [project configuration](concepts.md#where-definitions-live)
selects pinned definitions. Phases group workflows for display. Workflows order
tasks. Each task selects an agent prompt or a named command. The following are
examples from this repository, not files installed by the starter prompt:

| Phase | Workflow | Task sequence |
| --- | --- | --- |
| Plan | `onboarding` | Record the stack and configure component checks. |
| Plan | `specify` | Review the idea → write the specification → review it. |
| Plan | `plan-features` | Generate candidate plans → review them. |
| Build | `develop` | Implement → verify → review code. |

The [technical onboarding task](../prompts/plan/onboard-project-1dc4d2441847.md)
is narrower than the interactive prompt. It does not own the idea or specification.
Managed agent workflows currently require [a starting plan](plans.md#from-project-to-feature).
Review and validate candidates against the project's definitions before activating
them. Approve each execution separately, including retries.

## Try two rounds

Use a disposable copy of a project outside Agent Talk. Record the starting revision,
prompt revision, questions, decisions, changed files and unresolved blockers for
each round. These are evaluation instructions, not completed trial results.

1. **First visit.** Start with a rough idea and a repository that uses a different
   stack. Check that the session identifies the audience, discovers existing tools,
   asks about missing choices and waits for specification acceptance. Trace each
   proposed feature to a requirement and a check. Without definitions, expect a
   feature list, not runnable TOML.
2. **Return visit.** Start a fresh session with the saved files. Change one
   constraint, such as a performance target. Check that the agent identifies only
   affected requirements and plans, retains stable IDs and preserves local edits.
   Ask for another pass with no changes. Expect no duplicate files or tasks and
   no changes to history.

## Proposed installation experience

A future `mix agent_talk.init` would copy the starter set and matching definitions
into `agent-talk/`, configure project-specific source paths and report conflicts
without overwriting local work. No installer is available today. Test the manual
setup first, including how an external build supplies the native helper and
database dependencies without turning the target into an Elixir application.
