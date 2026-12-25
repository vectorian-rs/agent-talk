# Documentation

- Write explanations in the order the reader needs the information. State the problem before the solution, the purpose before the mechanism, and the concept before the implementation.
- Start a product rationale with the problem stated in the source material. Explain its consequence, then the need, then the solution. Do not invent an incident to illustrate the problem.
- Before drafting, outline the reader's questions in order. Each paragraph answers one question and gives the reader the context for the next. Remove repetition, rhetorical questions and unsupported claims.
- Increase detail by section: product rationale → concepts → requirements → implementation → data model. Keep field names and storage details in the last two sections.

# Prompts

- Keep only standalone Markdown prompts in `prompts/`. Do not require skills, activation commands, or other prompts.
- Start each prompt with one H1. Keep filename slugs short: lowercase the H1, omit the words `a` and `an`, and hyphenate the remaining words.
- Name each file `<slug>-<hash>.md`. Use the first 12 lowercase hexadecimal characters of SHA-256 over the exact file bytes. Update the filename and references after each edit.
- Record third-party sources, license notices, and local modifications in the root `LICENSE.md`.
