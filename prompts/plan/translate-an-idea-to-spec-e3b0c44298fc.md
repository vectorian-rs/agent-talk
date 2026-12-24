# Create a specification from an idea

Turn the idea into a concise description of what the system must do.
A developer should be able to implement it and a reviewer should be
able to verify it without guessing the intended behavior.

## Purpose and scope

Explain who has the problem, what they need to accomplish, and what
is in scope. Preserve explicit constraints and exclusions.

## Requirements

Group requirements by capability. Give each requirement a stable ID
and describe one observable behavior in plain language.

When changing an existing system, distinguish current behavior from
proposed behavior. Make clear what changes, what is removed, and
what must keep working.

## Scenarios

Give each requirement at least one concrete example.

- **Given** the starting conditions
- **When** an action or event occurs
- **Then** the expected result can be observed

Include failure cases and boundary conditions when they affect
the expected behavior.

## Open questions

If two plausible interpretations lead to different outcomes, state
the decision needed. Do not invent requirements to fill gaps.

Keep the spec short. Leave design decisions and implementation
tasks for later.
