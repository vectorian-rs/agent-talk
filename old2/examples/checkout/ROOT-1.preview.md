# Build

Confirm the assigned task, starting revision and allowed changes. Reproduce the gap through the actual caller.
Add a focused check. Make the smallest complete change, including affected callers and documentation.
Run the check and required project checks. Report the changed behavior, evidence and unresolved risks.
Do not publish without explicit authorization.

# Git

Check the branch, worktree status and target revision before editing. Inspect staged and unstaged changes separately.
Compare the intended commits against the merge base. Stage only owned changes and review the staged diff before committing.
Preserve unrelated work. Do not reset, clean, rewrite history or push without authorization.

# Task ROOT-1 (cli)

Derive the project ID and checkout digest for a planned CLI request without asking for a project argument.

## Context

- docs/mvp-spec.md
- lib/agent_talk/cli.ex
- test/cli_test.exs

## Constraints

- Use only the current Git worktree root's agent-talk.toml for project discovery. Do not send a request.

## Acceptance

- The root and a subdirectory return the same project_id and root_digest (lowercase hex SHA-256 of the canonical absolute root bytes without a newline).
- A missing, symlinked or malformed file or an unknown key fails locally, even with a valid parent project.

## Check

Use temporary nested repositories. Compare both results with an independently computed digest and report the refusal cases.
