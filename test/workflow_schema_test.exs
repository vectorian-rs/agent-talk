defmodule AgentTalk.WorkflowSchemaTest do
  use ExUnit.Case, async: true

  defp examples(path) do
    for [_, json] <- Regex.scan(~r/~~~json\n(.*?)\n~~~/s, File.read!(path)),
        do: JSON.decode!(json)
  end

  setup_all do
    schema = File.read!("priv/schemas/workflow-v1.schema.json") |> JSON.decode!() |> JSV.build!()
    records = examples("docs/contracts.md")
    for record <- records, do: assert({:ok, _} = JSV.validate(record, schema))

    [
      project,
      write_spec,
      spec,
      breakdown,
      plan,
      attempt,
      result,
      checks,
      task_review,
      spec_review
    ] =
      records

    subject = spec_review["subject"]

    for record <- [write_spec, spec, breakdown, plan, subject] do
      assert record["project"] == project["id"]
    end

    assert write_spec["outputs"][spec["id"]] == "specification"
    assert breakdown["inputs"][spec["id"]] == "specification"
    assert spec["id"] == plan["spec"] and spec["id"] == subject["spec"]
    assert subject["commit"] == plan["commit"]

    {:ok,
     schema: schema,
     planning: write_spec,
     spec: spec,
     plan: plan,
     attempt: attempt,
     result: result,
     checks: checks,
     task_review: task_review,
     spec_review: spec_review}
  end

  test "the minimal task files match the v1 examples and preview in plan order" do
    examples = examples("docs/tasks.md")
    dir = "examples/auth"
    paths = for id <- ~w(AUTH-1 AUTH-2 AUTH-3 AUTH-4), do: "#{dir}/#{id}.json"
    assert Enum.map(examples, & &1["id"]) == ~w(AUTH-1 AUTH-4)

    for task <- examples do
      id = task["id"]
      assert task == JSON.decode!(File.read!("#{dir}/#{id}.json"))

      preview =
        ExUnit.CaptureIO.capture_io(fn ->
          Mix.Tasks.Task.Preview.run(["#{dir}/project.json", id | paths])
        end)

      assert preview =~ "# Task #{id} (app)"
    end
  end

  test "project planning does not require the plan it produces", ctx do
    %{schema: schema, planning: task, plan: plan, attempt: attempt} = ctx
    standalone = attempt |> Map.delete("revision") |> Map.put("project", task["project"])
    assert {:ok, _} = JSV.validate(%{standalone | "task" => task["id"]}, schema)
    assert {:error, _} = JSV.validate(Map.put(attempt, "project", task["project"]), schema)
    assert {:error, _} = JSV.validate(%{task | "category" => "deploy"}, schema)
    assert {:error, _} = JSV.validate(%{plan | "tasks" => [task]}, schema)
  end

  test "the example covers every requirement and names typed dependency outputs", ctx do
    tasks = ctx.plan["tasks"]
    ids = Enum.map(ctx.spec["requirements"], & &1["id"])
    assert MapSet.new(Enum.flat_map(tasks, & &1["requirements"])) == MapSet.new(ids)

    Enum.reduce(tasks, %{}, fn task, seen ->
      refute Map.has_key?(seen, task["id"])

      for dep <- task["depends_on"], {name, type} <- Map.fetch!(seen, dep) do
        assert task["inputs"][name] == type
      end

      Map.put(seen, task["id"], task["outputs"])
    end)

    [build | _] = tasks
    deploy = List.last(tasks)
    assert {:error, _} = JSV.validate(%{ctx.plan | "tasks" => []}, ctx.schema)
    assert {:error, _} = JSV.validate(%{build | "outputs" => %{}}, ctx.schema)
    assert {:error, _} = JSV.validate(%{build | "inputs" => %{"web" => 123}}, ctx.schema)
    assert {:error, _} = JSV.validate(Map.delete(build, "requirements"), ctx.schema)
    assert {:error, _} = JSV.validate(%{build | "category" => "review"}, ctx.schema)
    assert {:error, _} = JSV.validate(Map.delete(build, "review"), ctx.schema)
    assert {:error, _} = JSV.validate(Map.delete(deploy, "target"), ctx.schema)
  end

  test "a task can pass while the integrated candidate fails", ctx do
    %{attempt: attempt, result: result, task_review: task, spec_review: spec} = ctx
    assert ctx.plan["revision"] == attempt["revision"]
    assert attempt["task"] in Enum.map(ctx.plan["tasks"], & &1["id"])
    assert Enum.all?([result, ctx.checks, task["subject"]], &(&1["attempt"] == attempt["id"]))
    assert task["subject"]["output"] == result["reference"]
    assert task["evidence"] == ctx.checks["reference"]
    assert task["outcome"] == "PASS" and spec["outcome"] == "FAIL"
    assert {:error, _} = JSV.validate(%{result | "status" => "expired"}, ctx.schema)
    assert {:error, _} = JSV.validate(%{result | "kind" => "evidence"}, ctx.schema)
    assert {:error, _} = JSV.validate(%{task | "evidence" => result["reference"]}, ctx.schema)
  end

  test "one review type restricts subjects and outcomes by scope", ctx do
    %{schema: schema, task_review: task, spec_review: spec} = ctx
    assert {:ok, _} = JSV.validate(%{task | "outcome" => "UPDATE"}, schema)
    assert {:ok, _} = JSV.validate(%{spec | "outcome" => "PASS"}, schema)

    for invalid <- [
          %{task | "outcome" => "FAIL"},
          %{spec | "outcome" => "UPDATE"},
          %{spec | "subject" => task["subject"]},
          %{task | "subject" => spec["subject"]},
          %{spec | "subject" => Map.delete(spec["subject"], "candidate")},
          Map.delete(task, "evidence"),
          Map.delete(spec, "criteria"),
          %{task | "findings" => " "}
        ] do
      assert {:error, _} = JSV.validate(invalid, schema)
    end
  end
end
