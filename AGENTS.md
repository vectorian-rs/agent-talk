# Prompts

- Keep only standalone Markdown prompts in `prompts/`. Do not require skills, activation commands, or other prompts.
- Start each prompt with one H1. Keep filename slugs short: lowercase the H1, omit the words `a` and `an`, and hyphenate the remaining words.
- Name each file `<slug>-<hash>.md`. Use the first 12 lowercase hexadecimal characters of SHA-256 over the exact file bytes. Update the filename and references after each edit.
- Record third-party sources, license notices, and local modifications in the root `LICENSE.md`.
