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

A future `mix agent_talk.init` could initialize the target folder without making it
an Elixir application. It would provide project configuration, pinned definitions
and one editable onboarding prompt. The installation would supply the other
default prompts locally. Projects could copy out individual defaults to customize
and version them. Repeating initialization should show differences and preserve
local changes. An execution must still identify the exact prompt it used.

This command and bundled prompt resolution are not available today. Before choosing
Hex or a standalone release, test how the distribution supplies the native process
helper and database dependencies in a non-Elixir project. Use the two trials above
to decide what initialization actually needs to automate.
