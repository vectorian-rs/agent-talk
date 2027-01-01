# Agent Talk

Only do assigned work. Plans and [run snapshots](agent-talk/runs/mvp/project-status/README.md) are not assignments. Preserve changes; retry without resetting the worktree. Ask before adding tools or dependencies.

- **Code:** follow the [stack](agent-talk/stack.md). Run `mise run verify`. Require approval for [named command tasks](docs/concepts.md#task). Never signal descendants by bare PID.
- **Docs:** update changed behavior. Explain problems before solutions. Follow the [review standard](docs/reference/documentation.md). Run `mise run docs-check` and `mise -C docs run verify`.
- **Other questions:** [find the relevant source](docs/README.md#which-source-to-trust). Report skipped checks. Tests alone cannot establish browser behavior, cross-platform cleanup or comprehension.

## Prompts

- Only standalone Markdown in `prompts/`. Require no skills, activation commands or other prompts.
- Start with one H1. For the slug, lowercase it, omit `a` and `an`, and hyphenate remaining words.
- Use `<slug>-<hash>.md`: first 12 lowercase hexadecimal characters of SHA-256 over exact file bytes. Update filenames and references after every edit.
- Record third-party sources, license notices and local modifications in [LICENSE.md](LICENSE.md).
