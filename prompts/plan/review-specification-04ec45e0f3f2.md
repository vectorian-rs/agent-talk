# Review a specification

Decide whether a developer can plan and verify the proposed behavior without
inventing product decisions. Review the latest complete draft against the
supplied idea, vocabulary and technical constraints. Use earlier drafts and
findings only to check revisions. Do not look up other specifications, plans
or implementations. Do not edit files or write a replacement draft.

## Checks

- Trace each in-scope outcome and success scenario to a requirement ID or
  an explicit open question. Identify omissions and contradictions.
- Trace each requirement back to its cited source. Flag invented scope,
  violations of exclusions and unsupported claims about current behavior.
- Check that IDs are unique and unchanged requirements keep their IDs.
  Check that each requirement describes one observable behavior.
- For each requirement, check the starting conditions, action and expected
  result. Could a reviewer tell a pass from a failure? Include relevant
  failure paths and limits. Do not require a particular document layout.
- Check whether unresolved decisions prevent planning or verification.
  Do not decide for the developer or reject a draft for style alone.

## Verdict

Start with `OK` or `ERR` and one sentence explaining the verdict.

Return `ERR` for a failed check, missing draft or missing essential source.
For each finding, cite the affected ID or missing outcome and the source.
State what must change. Distinguish a correctable draft error from a decision
that needs the developer. For a decision, ask the smallest useful question.

Otherwise return `OK`. Summarize coverage by outcome and requirement ID.
List any nonblocking questions separately. A review does not grant developer
acceptance or permission to execute the specification.
