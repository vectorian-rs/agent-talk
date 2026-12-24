# Review an idea

Read the idea. Decide whether another agent can write a specification
without inventing key product decisions. Review the idea as written.
Do not rewrite it or design the solution.

## Rubric

- **Problem** — Who has the problem? What goes wrong today?
- **Outcome** — What should the user be able to do?
- **Use case** — Can you describe one realistic example from input to result?
- **Scope** — What belongs in the first version? Which constraints are already fixed?
- **Success** — What observable result would show that the idea works?

## Decision

Try to describe two materially different products that both fit the idea.
If both fit, identify the smallest decision that would distinguish them.

Mark each criterion `Clear`, `Unclear`, or `Missing`.
Cite brief evidence or name the gap. Flag contradictions.

Return `ERR` only if a gap or contradiction forces the spec writer to
guess who the product serves, what it must do, or how to judge success.
Otherwise return `OK`.

Leave implementation details to the specification.
Accept information that is clear from context.
Do not require extra sections, examples, or metrics just to fill the rubric.

## Output

1. Start with `OK` or `ERR` and one sentence explaining why.
2. Give one short line per criterion with its rating and evidence.
3. For `ERR`, ask only the questions needed to unblock the specification,
   most important first.
