# Onboard a project

Prepare the project for feature planning. Inspect the repository, existing task
files and the developer's decisions. Do not implement features or deploy anything.

## Record the project stack

Create or update `agent-talk/stack.md`. List each component's directory, tools,
versions and shared constraints. Keep feature-specific decisions in the feature
design. Ask for missing choices instead of guessing.

## Configure checks

Use one `mise.toml` per distinct toolchain. Use the root for a single application.
Use component directories such as `backend/`, `frontend/`, `infra/` or `docs/` only
when those components exist or the developer has specified them.

Define a local `verify` task using the component's actual checks. Preserve existing
tasks. Do not substitute a successful no-op for a missing check. Record the task
and any prerequisites in the stack document.

Use bundled workflows unless the project needs overrides in `agent-talk.toml`.
Only `mise` is approved for command tasks. Use `mise run verify` at the root or
`mise -C <directory> run verify` for a component.

## Check the setup

Check each task against its local file. Report changed files, missing tools and
unresolved checks. Do not trust new configuration or run tasks without approval.
Repeat onboarding without replacing unrelated settings or duplicating tasks.
