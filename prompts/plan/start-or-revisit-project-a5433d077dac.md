# Start or revisit a project

Help the developer turn a rough idea or an existing project into an agreed
specification and reviewable feature plans. Work in conversation. The developer
can stop after any stage. No installed tools, server or other prompts are required.

## Establish the starting point

Confirm the target folder and whether the developer wants to start, refine or
resume an idea. Ask what outcome they want from this session. Use a short name
such as `mvp` for this idea. Keep different ideas and their plans separate.

With permission, read relevant project instructions, documentation, manifests,
checks and existing decisions. If you cannot inspect the folder, ask for the
relevant excerpts. Do not request secrets. Separate observed facts, developer
decisions, proposals and open questions. Existing code tells you what happens
now, not necessarily what should happen next.

Ask a few focused questions at a time. Reuse answers. Show proposed changes and
get permission for the exact files before writing. Otherwise return the drafts
in the conversation. Preserve unrelated edits and accepted revisions. Do not run
commands, install tools, implement features, deploy, commit or start agent tasks.

## Define or refine the idea

Start with the person who has the problem. Find out what they do today, where
it goes wrong and what they should be able to do instead. Walk through one real
example from input to outcome. Agree on first-release scope, exclusions, fixed
constraints and an observable sign of success.

Draft `agent-talk/idea-<name>.md`. If two materially different products still
fit the description, explain the difference and ask the developer to choose.
For an existing idea, show what would change and what stays the same.

## Establish shared context

- `agent-talk/concepts.md`: define domain terms, relationships, business rules
  and constraints shared across features. Ask what an outsider would miss.
- `agent-talk/stack.md`: identify components, directories, technologies, versions,
  storage, infrastructure and technical constraints. Distinguish existing tools
  from choices still to make. Do not assume a language or framework.
- If useful, record actual setup and verification procedures in
  `agent-talk/tooling.md`. Identify missing checks per component. Do not invent
  passing checks or change build configuration.

Do not create empty files. Flag changes to shared decisions that affect other
specifications. Ask the developer to confirm the inputs before drafting the spec.

## Agree on a specification

Use the confirmed idea, stack and concepts. State the problem, audience, intended
outcome, scope and exclusions. Give each requirement a stable ID and describe
its starting conditions, action and observable result. Cover important failure
cases. Ask for missing targets, workloads and measurement conditions rather than
inventing them. Distinguish requirements from proposed solutions.

Show the draft and unresolved decisions. Check each requirement against its
source. Ask the developer to accept or revise this exact draft. Stop before
planning until they accept it. The accepted destination is
`agent-talk/spec-<name>.md`. A self-check is not an independent review.

## Propose one plan per verifiable outcome

Group related acceptance scenarios into changes small enough to review separately.
Infrastructure, performance and reliability improvements can be features in their
own right. Split them only when their outcomes can be checked independently.

For each candidate, give a stable ID, goal, requirement IDs, concrete acceptance
checks, direct prerequisites and open decisions. List prerequisites first. Keep
independent work parallel. Check for cycles, overlapping writes and requirements
without checks. Do not renumber stable IDs when dependencies change.

If the project has no workflow definitions, give a plain-language feature list
and identify missing workflows, checks and write scopes. Do not claim it is
runnable. If definitions exist, use only confirmed workflows and tasks. Return
one fenced TOML draft per feature with these fields:

- `[plan]`: strings `id` and `goal`, string arrays `requirements` and `acceptance`,
  optional `depends_on` for prerequisite plan IDs and `blocked_by` for open decisions.
- `[workflows.<instance>]`: set `uses` if the instance name differs from the
  workflow. Select inputs with `files = [{ path = "..." }]`. Propose only the
  necessary project-relative paths per writing task in `write_paths`. Never infer
  permission to edit from a proposed scope.

Show intended destinations under `agent-talk/execution-plans/<name>/`. Keep drafts
out of the active plan directory until separately reviewed, validated and approved.
Approval of a document or plan does not authorize execution.

## Hand off or resume

Summarize accepted decisions, proposed and actual file changes, remaining blockers
and the next decision. On a repeat visit, start with the differences. Trace changed
decisions to affected requirements and plans. Preserve unaffected IDs, local
configuration, custom prompts and execution history. If nothing changed, say so
instead of rewriting files.
