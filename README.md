# Agent Talk

Agent Talk helps you give a coding agent one task and check the result. You decide what to build, which instructions to use and when to continue.

For example, “add sign-in” is too broad to check in one step. Start with “deny access to the account page without a valid session.” You can test that rule before you add a sign-in form.

## Try one task

From the Agent Talk checkout, preview [AUTH-1](examples/auth/AUTH-1.json). This needs no hub or model.

~~~sh
mix task.preview examples/auth/project.json AUTH-1 examples/auth/AUTH-1.json
~~~

Read the reusable instructions first. The task comes last. Compare **Acceptance** (what must happen) with **Check** (how to prove it).

**Next:** [Follow the workflow](WORKFLOW.md) · [Find a command](WORKFLOW.md#commands-by-step) · [Read a task file](docs/tasks.md#read-a-task-file)

## What Agent Talk does

| You want to | Use | Result |
|---|---|---|
| Check a plan before coding | [Task preview](docs/tasks.md#preview-one-task-now) | Validate the supplied task files. Read one task in isolation. |
| Review reusable instructions | [Compose](docs/prompts.md#use-one-checkout-across-projects) | See the prompt, its parts and its digest. |
| Record a local command | [Track](docs/hub.md#run-the-hub-and-cli) or [run](docs/hub.md#try-a-prompt-without-a-model) | Get an attempt ID. Use `run` to add a reviewed prompt to private task text. |
| Compare results | [Dashboard and assessment](docs/hub.md#review-an-attempt) | Check duration and exit status. Record your decision separately. |

The CLI runs commands locally with your permissions. One local hub records attempts across projects in SQLite. The API requires authentication. A successful command does not prove that the task passed.

Task files support **preview only**. Agent Talk does not start the next task, retry work, approve changes or deploy your app.

## Read more

| Topic | Guide |
|---|---|
| Use Agent Talk | [Workflow](WORKFLOW.md) · [Local hub](docs/hub.md) · [Run one Pi trial](docs/manual-trial.md) |
| Define work | [Tasks](docs/tasks.md) · [Four contracts](docs/contracts.md) · [Prompt catalog](docs/prompts.md) |
| Understand the design | [Task format research](docs/research/task-format.md) · [Usage metrics](docs/instrumentation.md) · [Prompt evaluation proposal](docs/gepa.md) |
| Develop Agent Talk | [Server specification](docs/mvp-spec.md) · [Implementation plan](docs/implementation-plan.md) · [Current status and release checks](docs/mvp-verification.md) |
