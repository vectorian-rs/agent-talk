defmodule AgentTalk.PlanTest do
  use ExUnit.Case, async: true
  alias AgentTalk.{Plan, Prompts}

  setup do
    project = JSON.decode!(File.read!("examples/project.json"))
    tasks = JSON.decode!(File.read!("examples/plan.json"))
    %{catalog: Prompts.load("prompts"), project: project, tasks: tasks}
  end

  test "shared labels accept one to forty ASCII identifier characters" do
    assert Plan.label?("0")
    assert Plan.label?(String.duplicate("Ab_-", 10))

    for value <- [nil, 1, "", "a/b", "a\n", "é", String.duplicate("x", 41)],
        do: refute(Plan.label?(value))
  end

  test "preview isolates one task and replays its exact guidance", ctx do
    %{prompt: prompt, task: task, parts: selection} =
      preview(ctx, ctx.tasks, "B1")

    assert selection == ~w(build/implement-frontend stacks/astro stacks/typescript tooling/mise)
    assert task =~ "Three spaces"
    refute task =~ "sanitized"
    assert {:ok, pack} = Prompts.compose(ctx.catalog, selection)
    assert pack.prompt == prompt
    assert Prompts.replay!("prompts", Prompts.manifest(pack)).prompt == prompt
    assert preview(ctx, ctx.tasks, "D1").parts == ["deploy/check-logs"]
  end

  test "the Mix task previews one local task and refuses duplicate JSON keys" do
    args = ["examples/project.json", "examples/plan.json", "B2"]
    out = ExUnit.CaptureIO.capture_io(fn -> Mix.Tasks.Plan.Preview.run(args) end)

    assert %{
             "stage" => "build",
             "depends_on" => ["B1"],
             "parts" => ["build/code-review", "stacks/astro", "stacks/typescript"]
           } = JSON.decode!(out)

    refute out =~ "sanitized"
    refute out =~ "Three spaces show an error"

    assert_raise ArgumentError, ~r/duplicate key/, fn ->
      Prompts.decode_unique!(~s([{"id":"B1","id":"B2"}]))
    end
  end

  test "dependencies name earlier tasks in declaration order without loading their contents",
       ctx do
    [first, review, logs] = ctx.tasks
    assert preview(ctx, ctx.tasks).depends_on == []
    deps = ["B2", "B1"]
    dependent = Map.put(logs, "depends_on", deps)
    selected = preview(ctx, [first, review, dependent], "D1")
    assert selected.depends_on == deps
    assert selected.prompt == preview(ctx, ctx.tasks, "D1").prompt
    refute selected.task =~ "Ada"
    refute Map.has_key?(Prompts.manifest(selected), "depends_on")
  end

  test "reject invalid dependencies even on an unselected task", ctx do
    [first, review, logs] = ctx.tasks

    for deps <- [nil, "B1", [1], ["missing"], ["B1", "B1"], ["B2"], ["D1"]] do
      assert_raise ArgumentError, ~r/dependencies at task 2/, fn ->
        preview(ctx, [first, Map.put(review, "depends_on", deps), logs])
      end
    end
  end

  test "a release target changes task input without duplicating release instructions", ctx do
    task = %{List.last(ctx.tasks) | "activity" => "deploy/release"}
    dev = preview(ctx, [task], "D1")
    prod = preview(ctx, [%{task | "target" => "prod"}], "D1")
    assert dev.parts == ["deploy/release"]
    assert dev.digest == prod.digest
    refute dev.task == prod.task
    assert prod.task =~ "(prod)"
    refute Map.has_key?(Prompts.manifest(prod), "task")
  end

  test "project settings resolve stacks once; tasks select only relevant checks", ctx do
    task = %{hd(ctx.tasks) | "activity" => "build/implement-backend", "target" => "api"}
    tasks = [Map.put(task, "methods", ["property"])]
    rust = preview(ctx, tasks)
    elixir = preview(put_in(ctx.project["targets"]["api"], ["elixir"]), tasks)

    assert elixir.parts ==
             ~w(build/implement-backend stacks/elixir verification/property tooling/mise)

    refute rust.digest == elixir.digest

    assert rust.parts ==
             ~w(build/implement-backend stacks/rust verification/property tooling/mise)
  end

  test "TLA+ tasks stay separate and the whole plan must use compatible methods", ctx do
    [first, second | _] = ctx.tasks

    author =
      Map.merge(first, %{
        "activity" => "build/create-formal-verification",
        "methods" => ["create-tla"]
      })

    verifier = Map.merge(second, %{"activity" => "build/verify", "methods" => ["verify-tla"]})
    tasks = [author, verifier]
    assert "verification/create-tla" in preview(ctx, tasks).parts
    review = preview(ctx, tasks, "B2")
    assert "verification/verify-tla" in review.parts
    refute "verification/create-tla" in review.parts

    for methods <- [~w(create-tla), ~w(create-tla verify-tla), ~w(verify-tla tla)] do
      invalid = %{verifier | "methods" => methods}
      assert_raise ArgumentError, ~r/task 2/, fn -> preview(ctx, [author, invalid]) end
    end
  end

  test "reject ambiguous tasks and invalid settings before returning any preview", ctx do
    task = hd(ctx.tasks)

    for {field, value} <- [
          {"id", "B1"},
          {"target", "unknown"},
          {"activity", "@build"},
          {"activity", "stacks/elixir"},
          {"activity", "build/missing"},
          {"input", " "},
          {"check", nil},
          {"result", []},
          {"tools", ["gh"]},
          {"tools", ["mise", "mise"]},
          {"methods", ["unknown"]},
          {"stacks", ["rust"]},
          {"approved", true},
          {"command", "false"}
        ] do
      invalid = Map.put(%{task | "id" => "X"}, field, value)
      assert_raise ArgumentError, fn -> preview(ctx, [task, invalid]) end
    end

    assert_raise ArgumentError, fn -> preview(ctx, ctx.tasks, "missing") end
    assert_raise ArgumentError, fn -> preview(ctx, [Map.delete(task, "check")]) end

    assert_raise ArgumentError, fn ->
      preview(put_in(ctx.project["targets"]["api"], ["missing"]), [task])
    end

    assert_raise ArgumentError, fn ->
      preview(put_in(ctx.project["tools"], ["missing"]), [task])
    end
  end

  test "every active activity has one short Markdown prompt and one category", ctx do
    for category <- ~w(plan build deploy) do
      activities =
        Enum.filter(Map.keys(ctx.catalog.files), &String.starts_with?(&1, category <> "/"))

      assert activities != []

      for activity <- activities do
        assert {:ok, pack} = Prompts.compose(ctx.catalog, [activity])
        assert pack.stage == category
        assert pack.parts == [activity]
        assert length(String.split(pack.prompt)) <= 100
      end
    end

    refute Enum.any?(Map.keys(ctx.catalog.files), &String.starts_with?(&1, "stages/"))
  end

  defp preview(ctx, tasks, id \\ "B1"), do: Plan.preview!(ctx.catalog, ctx.project, tasks, id)
end
