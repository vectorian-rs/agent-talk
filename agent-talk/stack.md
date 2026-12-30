# Project stack

Use this stack for all Agent Talk features. Record only feature-specific decisions and contracts in the feature design.

| Directory | Verification | Prerequisites |
| --- | --- | --- |
| Repository root | [mise run verify](../mise.toml) | Mix project and ExUnit tests (created during bootstrap) |
| `docs/` | [mise -C docs run verify](../docs/mise.toml) | Git and xmllint |

| Component | Technology |
| --- | --- |
| Language | Elixir 1.19 |
| Runtime | Erlang/OTP 28 |
| Build | Mix builds `agent-talk-exec` with Cargo and Rust 1.87+ (macOS or Linux). |
| Testing | ExUnit, Cargo tests and Python 3 for offline Pi and pipe fixtures |
| Database | SQLite |
| Database driver | Exqlite |
| Configuration | toml_elixir |
| HTTP server | Bandit |
| HTTP routing | Plug |
| API | Local HTTP, JSON |
| UI | Server-rendered HTML with EEx |
| CLI | Elixir CLI using the same application logic |
| Agent integration | Pi CLI, JSON event stream |
| Default model | `gpt-6.3-astra` |
| Default thinking level | `medium` |
| Command tasks | Named mise tasks only, from the assigned worktree. |
| Process execution | One `agent-talk-exec` per Erlang Port. Rust supplies null stdin, output streaming, deadlines and OS signals. Git reads the index and commit history. |
| Cancellation | Signal the unreaped child’s group. For attached descendants in other groups use macOS audit tokens or Linux pidfds (kernel 5.3+). Linux also requires procfs with readable `/proc/<pid>/stat` and `/proc/<pid>/task/<tid>/children` (`CONFIG_PROC_CHILDREN=y`). Never fall back to a bare descendant PID. Report unavailable discovery or identity checks as cleanup errors. Detached daemons are not contained. |
| Agent execution | Each approved task starts a fresh Pi session in its assigned Git worktree. |
| Working state | One persistent worktree per independent implementation branch. Retries reuse it without a reset. |
| Content | SQLite `content(hash, data, size_bytes)` uses the SHA-256 hash of the exact bytes as its primary key. |
| Attempts | SQLite `executions` records the plan run, workflow, task, worktree, `loop_count`, `trigger_execution_id`, results and [content hashes](../docs/instrumentation.md). |
