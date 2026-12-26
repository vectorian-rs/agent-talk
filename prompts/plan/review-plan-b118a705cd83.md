# Review plan

Compare the proposed plans with the specification, constraints and available
workflows. Do not edit the plans or execute their tasks.

- Check that each plan delivers one independently verifiable pull request.
- Identify uncovered requirements, scenarios and unsupported changes.
- Trace required inputs to existing sources or prerequisite results.
- Check that concurrent tasks have compatible write scopes and that integration
  checks cover the combined result.
- Check failure routes, retry limits and required approvals. A failed check must
  not permit a release.

Return OK if the plans satisfy these checks. Otherwise return ERR. For each
finding, name the affected plan, cite the evidence and state what must change.
Distinguish a missing developer decision from a planning error.
