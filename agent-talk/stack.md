# Project stack

These constraints apply to Agent Talk itself. Projects that use Agent Talk can have different stacks. The table describes technology choices, not which features are complete.

## Shared technology

| Component | Constraint |
| --- | --- |
| Application | Elixir 1.19 on Erlang/OTP 28. Elixir owns workflow decisions, agent communication and evidence. |
| Native process control | Mix builds `agent-talk-exec` with Cargo and Rust 1.87+. Use an Erlang Port for process supervision on macOS and Linux. Linux requires kernel 5.3+ and readable procfs process and child records (`CONFIG_PROC_CHILDREN=y`). |
| Working state | Git worktrees for source changes. |
| Configuration and instructions | TOML with toml_elixir for definitions and settings. Markdown for instructions and project knowledge. |
| History | SQLite with Exqlite. Identify stored content by the SHA-256 hash of its exact bytes. |
| Agent tasks | Pi CLI with a JSON event stream. |
| Command tasks | Named mise tasks in the assigned worktree. |
| Local interfaces | Bandit and Plug. The Elixir CLI and operator use local HTTP/JSON. The server renders HTML with EEx and calls the same application API in process. |

## Project checks

| Directory | Verification | Prerequisites |
| --- | --- | --- |
| Repository root | [mise run verify](../mise.toml) | Build tools above, Git, ExUnit, Cargo tests and Python 3 for offline fixtures. |
| `docs/` | [mise -C docs run verify](../docs/mise.toml) | Git and xmllint. |

Keep model, effort and execution limits in [project configuration](../agent-talk.toml). See [execution and evidence](../docs/instrumentation.md#execution-boundaries) for implementation details.
