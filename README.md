| Concept | Format | Purpose |
|---|---|---|
| **Idea** | Markdown | Describes the problem, motivation, and desired outcome. |
| **Spec** | TOML | Defines features, functional and non-functional requirements, and acceptance scenarios using `WHEN` and `THEN`. |
| **Plan** | TOML | Contains concrete tasks, their dependencies, and execution settings. |
| **Prompt** | Markdown | Contains reusable, independent, content-addressed engineering instructions. |
| **Task** | TOML | The smallest executable unit. Contains instructions, requirement references, prompts, precise context, and execution settings. |
| **Workflow** | TOML | Composes reusable tasks into an ordered engineering process with explicit failure transitions. |
| **Executor** | Elixir | Resolves references, assembles context, executes tasks, enforces limits, and records measurements. |
