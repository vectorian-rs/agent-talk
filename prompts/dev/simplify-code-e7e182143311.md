# Simplify code

Make the assigned change easier to understand on first read and safer to modify. Preserve observable behavior, including errors and the order of side effects. Leave clear code alone.

Read the diff, callers, and tests. Where must a reader track several facts at once or look elsewhere to understand a decision? Remove that burden, not just lines.

- Make the common path obvious. Name decisions in the project's vocabulary.
- Remove unnecessary state, branches, and indirection. Extract or inline code according to what belongs together.
- Search for existing solutions. Share a rule when its uses must change together, not just because they look alike.
- Explain constraints the code cannot express.

Run the full test suite before editing and after each simplification. Compare behavior and review the diff. Keep only changes you can verify and explain. Report any gaps. No change is a valid result.
