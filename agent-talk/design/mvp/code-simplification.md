# Code simplification

Submitting one task builds inputs for other tasks, even when execution is blocked. Remove that work first, then simplify Pi stream validation and finally history retrieval. All counts below are fixture-specific observations from `617c2c95286223219310550d88b051b1d8795e52`, not expected gains.

## 1. Resolve the plan before assembling the selected input

Execution rebuilds the full preview and then assembles the selected input again. Break the `Input`–`Plan`–`Prerequisites` cycle by separating resolution from assembly and sharing file validation. Keep full previews, dependency, conflict, scope and command checks, including #83’s binding of command approval to the worktree root.

On submission, resolve under the worktree lock and check readiness before assembly. Assemble only the selected task from current source, feedback and evidence. Compare the approval digest before recording or launching. Never trust submitted Markdown or use a global cache.

| Operation | Setup reads | Assemblies | Target assemblies |
| --- | ---: | ---: | ---: |
| Status / catalog | 7 / 14 | 0 each | 0 each |
| Full two-agent preview | 37 | 2 | 2 |
| Blocked submission / prerequisite confirmation | 37 each | 2 each | 0 each |
| Stale input | 42 | 3 | 1 |
| Successful fake execution | 43 | 3 | 1 |

Verify the cycle is gone and reduce setup reads separately from strict worktree measurement. For unchanged input, compare exact Markdown, manifest, hashes and stored bytes. In the browser, reject stale approval without side effects, then preview and approve again for exactly one successful fake launch.

## 2. Simplify the Pi protocol

`Pi.event/4` scored 48 in cognitive complexity. Seventeen focused tests made 66 Pi calls and 63 native launches. Remove repeated stream and tool checks while keeping process setup, deadlines and cleanup in `Pi.run/3`. Require lower validation complexity and fewer launches for equivalent coverage, not just a file split.

Test whole and split streams directly: valid, malformed and incomplete events, optional sections, input and argument identity, parallel completion with ordered results, and provider billing versus estimates. Keep fake-process tests for literal argv, environment isolation, timeout and cleanup. In the browser, compare approved input, output, trace and verdict with stored evidence.

## 3. Simplify history retrieval

The list used 2 SQL queries. One detail page used 25, including 20 content queries for 18 distinct hashes. Batch distinct content and skip unused definitions when rendering. Preserve complete evidence for other callers.

Require fewer detail queries, no duplicate retrieval and no list regression. Compare identical HTML for the exact saved attempt, original bytes and hashes, and missing values versus zero. Check an empty project without creating a SQLite database. Restart and refresh in the browser without writes or reruns.

## Acceptance for each change

Give each change one execution plan and one implementation PR with focused and full offline tests, browser acceptance and independent review. Run fresh, matched before/after measurements on that PR’s actual base and candidate. Report the relevant counts, complexity and application and test LOC without LOC targets.

Preserve public interfaces, dependencies, instrumentation, measurement rules, SQLite schema and the narrow Rust boundary. No unrelated cleanup or change to the MVP feature count.
