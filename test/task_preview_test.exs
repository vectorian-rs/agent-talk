defmodule AgentTalk.TaskPreviewTest do
  use ExUnit.Case, async: true
  import ExUnit.CaptureIO
  alias AgentTalk.{Prompts, TaskDefinition}
  alias Mix.Tasks.Task.Preview

  @dir "examples/checkout/"
  @paths Enum.map(~w(ROOT-1 ROOT-2 ROOT-3), &(@dir <> &1 <> ".json"))
  @args [@dir <> "project.json", "ROOT-1" | @paths]

  setup do
    %{
      catalog: Prompts.load("prompts"),
      project: read(hd(@args)),
      tasks: Enum.map(@paths, &read/1)
    }
  end

  test "the real local caller renders the example byte-for-byte, with JSON opt-in" do
    expected = File.read!(@dir <> "ROOT-1.preview.md")
    assert capture_io(fn -> Preview.run(@args) end) == expected
    out = capture_io(fn -> Preview.run(["--json" | @args]) end)
    result = JSON.decode!(out)
    assert result["input"] == expected
    assert result["task_renderer"] == "task-v1"
    assert result["parts"] == ~w(build/implement tooling/git)
    assert result["components"] == read(hd(@paths))["prompts"]
    assert result["tools"] == ~w(read edit write bash)
    assert result["digest"] == Prompts.hash(result["prompt"])
    assert result["digest"] != Prompts.hash(expected)
  end

  test "task preview resolves only the exact catalog filenames", ctx do
    task = hd(ctx.tasks)
    paths = ~w(build/8c453864eec2-implement.md tooling/a218975d0621-git.md)
    assert preview(ctx, [%{task | "prompts" => paths}]).components == paths

    for path <- ~w(build/implement build/000000000000-implement.md build/8c453864eec2-verify.md) do
      assert_raise ArgumentError, fn -> preview(ctx, [%{task | "prompts" => [path]}]) end
    end
  end

  test "review binds ordered IDs only, never predecessor prose or permissions", ctx do
    result = TaskDefinition.preview!(ctx.catalog, ctx.project, ctx.tasks, "ROOT-3")
    assert result.depends_on == ["ROOT-1", "ROOT-2"]
    assert result.harness == "pi" and result.model == "review" and result.tools == ["read"]
    assert result.parts == ["build/code-review"]
    assert result.input =~ "# Task ROOT-3 (project)"
    refute result.input =~ "## Constraints"
    refute result.input =~ "temporary nested repositories"
    assert Prompts.replay!("prompts", Prompts.manifest(result)).prompt == result.prompt
  end

  test "object order is irrelevant, but array order and private text matter", ctx do
    task = hd(ctx.tasks)

    reordered = task |> JSON.encode!() |> Prompts.decode_unique!()
    assert preview(ctx, [reordered]) == preview(ctx, [task])
    changed = update_in(task, ["task_description", "acceptance"], &Enum.reverse/1)
    assert preview(ctx, [changed]).input != preview(ctx, [task]).input
    assert preview(ctx, [changed]).digest == preview(ctx, [task]).digest
    minimal = update_in(task["task_description"], &Map.drop(&1, ~w(context constraints)))
    refute preview(ctx, [minimal]).input =~ "## Context"
  end

  test "schema rejects bad data even in an unselected task", ctx do
    [a, b | _] = ctx.tasks

    for invalid <- [
          Map.delete(b, "model"),
          Map.put(b, "approved", true),
          %{b | "version" => 2},
          %{b | "tools" => ["read", "read"]},
          %{b | "tools" => "read"},
          %{b | "model" => "coding\n"},
          put_in(b["task_description"]["context"], ["docs/file\n"]),
          %{b | "prompts" => []},
          %{b | "prompts" => ["stacks/ff0eb9b3f9e9-rust.md"]},
          %{b | "prompts" => ~w(build/38ffc10239db-verify.md build/8c453864eec2-implement.md)},
          put_in(b["task_description"]["acceptance"], []),
          put_in(b["task_description"]["objective"], " \t"),
          put_in(b["task_description"]["check"], "ok\n# Extra"),
          put_in(b["task_description"]["context"], ["../escape"]),
          put_in(b["task_description"]["context"], ["/private/file"]),
          put_in(b["task_description"]["status"], "done")
        ] do
      assert_raise ArgumentError, ~r/task 2/, fn -> preview(ctx, [a, invalid]) end
    end
  end

  test "validates dependency order, project, catalog and method compatibility across all tasks",
       ctx do
    [a, b, review] = ctx.tasks

    for tasks <- [
          [],
          [a, a],
          [review, a, b],
          [a, %{b | "depends_on" => ["missing"]}],
          [a, %{b | "depends_on" => [b["id"]]}],
          [a, %{b | "target" => "missing"}],
          [a, %{b | "prompts" => ["build/000000000000-no-such.md"]}],
          [
            a,
            %{
              b
              | "prompts" =>
                  ~w(build/38ffc10239db-verify.md verification/3b327d19f39d-create-tla.md)
            }
          ],
          [a, %{b | "prompts" => ~w(build/38ffc10239db-verify.md tooling/25fbea02b1ad-gh.md)}],
          [a, %{b | "prompts" => ~w(build/38ffc10239db-verify.md stacks/ff0eb9b3f9e9-rust.md)}]
        ] do
      assert_raise ArgumentError, fn -> preview(ctx, tasks) end
    end

    assert_raise ArgumentError, fn -> preview(ctx, [b]) end
  end

  test "stack guidance is explicit and never duplicated; capabilities are not guidance", ctx do
    ctx = put_in(ctx.project["targets"]["cli"], ["rust"])
    task = %{hd(ctx.tasks) | "tools" => []}
    assert preview(ctx, [task]).components == task["prompts"]

    selected =
      ~w(build/8c453864eec2-implement.md base/8843e07b0273-ponytail.md stacks/ff0eb9b3f9e9-rust.md tooling/a218975d0621-git.md)

    result = preview(ctx, [%{task | "prompts" => selected}])
    assert result.parts == ~w(base/ponytail build/implement stacks/rust tooling/git)
    assert result.tools == []
  end

  @tag :tmp_dir
  test "fails closed on duplicate JSON keys, malformed and oversized files", %{tmp_dir: dir} do
    path = Path.join(dir, "bad.json")

    for input <- [
          ~s({"task_description":{"check":"a","check":"b"}}),
          "{",
          String.duplicate(" ", 65_537)
        ] do
      File.write!(path, input)
      assert_raise Mix.Error, fn -> Preview.run(@args ++ [path]) end
    end
  end

  test "validate structured reports separately; a report cannot self-assess" do
    report = File.read!(@dir <> "report.json")
    assert TaskDefinition.report!(report) == JSON.decode!(report)

    for bad <- [
          ~s({"summary":"ok","summary":"bad","evidence":[],"untested":[]}),
          ~s({"summary":"ok","evidence":[],"untested":[],"approved":true}),
          ~s({"summary":"ok","evidence":[]}),
          ~s({"summary":" ","evidence":[],"untested":[]})
        ] do
      assert_raise ArgumentError, fn -> TaskDefinition.report!(bad) end
    end
  end

  defp read(path), do: path |> File.read!() |> Prompts.decode_unique!()
  defp preview(ctx, tasks), do: TaskDefinition.preview!(ctx.catalog, ctx.project, tasks, "ROOT-1")
end
