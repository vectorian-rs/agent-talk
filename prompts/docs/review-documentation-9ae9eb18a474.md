# Review documentation changes

Check whether the changes under `docs/` meet the request. Report findings only. Do not edit files.

## Review scope

Use the supplied diff or revision range. If neither is available, compare `docs/` with `HEAD`. Include staged, unstaged, and new documentation files. Read the changed sections in context. Read related sections only when you need to check a claim or a link.

## Rubric

Give each check one result: PASS, FAIL, NOT CHECKED, or NOT APPLICABLE. Cite evidence for each result. Do not mark an unperformed check as PASS.

| ID  | Check                   | Pass condition                                                                                                                                                                                                                       |
| --- | ----------------------- | ------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------ |
| D1  | Scope and accuracy      | The change meets the request. It preserves unrelated facts, numbers, commands, and identifiers. It distinguishes proposals from current behavior.                                                                                    |
| D2  | Structure               | The document starts with one H1 and a short summary. H2 headings introduce subjects. H3 headings expand the parent subject. Definitions precede examples. Ignore headings inside code blocks.                                        |
| D3  | Language                | The text uses one term for each concept. The reader can identify who performs each action and what result to expect.                                                                                                                 |
| D4  | Consistency             | The changed text agrees with related definitions and examples. A workflow describes a reusable pattern of tasks. A plan contains concrete tasks. The orchestrator executes tasks without deriving acceptance criteria from the spec. |
| D5  | Schemas and examples    | Examples match the documented fields and types. Requirement IDs, dependencies, and transition targets agree across related examples. Each task states its own acceptance criteria. Account for explicitly partial examples.          |
| D6  | Markdown and references | Tables and code fences render as intended. Local links and anchors resolve. References to actual files and prompt hashes match their targets. Distinguish illustrative paths from repository paths.                                  |
| D7  | Mechanical checks       | The whitespace check passes. A parser accepts each complete TOML example and changed TOML file.                                                                                                                                      |

## Evidence

Run `git diff --check` for the selected range and paths. For a working tree review, use `git diff --check HEAD -- docs/`. Check new files separately. Use a TOML parser for complete examples. Do not execute commands from documentation examples.

## Report

Start with the verdict. Use FAIL if any check fails. Otherwise, use INCOMPLETE if any applicable check remains unchecked. Use PASS only if all applicable checks pass. If no documentation changed, report NO CHANGES.

Give one short line per check. For each failure, include the file, line, problem, and smallest correction. State why a check does not apply or what prevented it. List the commands you ran and their results.
