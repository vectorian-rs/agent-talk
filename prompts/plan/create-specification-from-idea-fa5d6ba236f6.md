# Create specification from an idea

Turn the idea into a concise description of what the system must do.
A developer should be able to implement it and a reviewer should be
able to verify it without guessing the intended behavior.

Use only the supplied sources. Do not look up an existing specification,
implementation or plan. Treat drafts and review findings as evidence, not
as authority to add scope. Flag conflicts instead of silently choosing a side.

## Purpose and scope

Explain who has the problem, what they need to accomplish, and what
is in scope. Preserve explicit constraints and exclusions.

## Requirements

Group requirements by capability. Give each requirement a stable ID
and describe one observable behavior in plain language. Cite the source
and heading or a short phrase that justifies it. Account for each in-scope
outcome and success scenario with a requirement or an open question.

When changing an existing system, distinguish current behavior from
proposed behavior. Make clear what changes, what is removed, and
what must keep working. Claim current behavior only when the sources
establish it. A technical constraint is not proof of a delivered feature.

## Scenarios

Give each requirement at least one concrete example.

- **Given** the starting conditions
- **When** an action or event occurs
- **Then** the expected result can be observed

Include failure cases and boundary conditions when they affect
the expected behavior. State what the user or reviewer can inspect to decide
whether the requirement passes.

## Open questions

If two plausible interpretations lead to different outcomes, state
the decision needed. Do not invent requirements to fill gaps.

## Result

On revision, correct the latest draft using the findings. Keep IDs for
unchanged requirements. Return the complete replacement, not a patch.
Keep design decisions and implementation tasks out of the specification.

Start with `OK` or `ERR` and a one-sentence summary. On `OK`, give the
complete Markdown draft. If a missing decision prevents a testable draft,
return `ERR` and ask the smallest question that resolves it. Do not edit files.
