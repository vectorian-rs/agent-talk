defmodule AgentTalk.WorkflowSchemaTest do
  use ExUnit.Case, async: true

  setup_all do
    schema = File.read!("priv/schemas/workflow-v1.schema.json") |> JSON.decode!() |> JSV.build!()

    records =
      for [_, json] <- Regex.scan(~r/~~~json\n(.*?)\n~~~/s, File.read!("docs/contracts.md")) do
        record = JSON.decode!(json)
        assert {:ok, _} = JSV.validate(record, schema)
        record
      end

    [project, write_spec, spec, breakdown, plan, attempt, result, checks, assessment, review] =
      records

    for record <- [write_spec, spec, breakdown, plan, review] do
      assert record["project"] == project["id"]
    end

    assert write_spec["outputs"][spec["id"]] == "specification"
    assert breakdown["inputs"][spec["id"]] == "specification"
    assert spec["id"] == plan["spec"] and spec["id"] == review["spec"]
    assert review["commit"] == plan["commit"]

    {:ok,
     schema: schema,
     planning: write_spec,
     spec: spec,
     plan: plan,
     attempt: attempt,
     result: result,
     checks: checks,
     assessment: assessment,
     review: review}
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

  test "task verification and specification failure are independent", ctx do
    %{schema: schema, attempt: attempt, result: result, assessment: assessment} = ctx
    assert ctx.plan["revision"] == attempt["revision"]
    assert attempt["task"] in Enum.map(ctx.plan["tasks"], & &1["id"])
    assert Enum.all?([result, ctx.checks, assessment], &(&1["attempt"] == attempt["id"]))
    assert assessment["output"] == result["reference"]
    assert assessment["evidence"] == ctx.checks["reference"]
    assert assessment["outcome"] == "verified" and ctx.review["outcome"] == "failed"
    assert {:error, _} = JSV.validate(Map.delete(ctx.review, "candidate"), schema)
    assert {:error, _} = JSV.validate(%{result | "status" => "expired"}, schema)
    assert {:error, _} = JSV.validate(%{result | "kind" => "evidence"}, schema)
    assert {:error, _} = JSV.validate(%{assessment | "evidence" => result["reference"]}, schema)
  end
end
