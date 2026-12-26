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
| Build | Mix |
| Testing | ExUnit |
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
| Process execution | Elixir ports with explicit timeouts |
| Agent execution | `run_pi(worktree, prompt, context, feedback)` starts a fresh session in the assigned Git worktree. |
| Working state | One persistent worktree per independent implementation branch. Retries reuse it without a reset. |
| Content | SQLite `content(hash, data, size_bytes)` uses the SHA-256 hash of the exact bytes as its primary key. |
| Attempts | SQLite `executions` records the plan run, workflow, task, worktree, `loop_count`, `trigger_execution_id`, results and [content hashes](../docs/instrumentation.md). |
