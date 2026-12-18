defmodule AgentTalk.WorkflowSchemaTest do
  use ExUnit.Case, async: true

  test "the documented records describe one linked example" do
    schema = File.read!("priv/schemas/workflow-v1.schema.json") |> JSON.decode!() |> JSV.build!()

    records =
      for [_, json] <- Regex.scan(~r/~~~json\n(.*?)\n~~~/s, File.read!("docs/contracts.md")) do
        record = JSON.decode!(json)
        assert {:ok, _} = JSV.validate(record, schema)
        record
      end

    [project, spec, plan, attempt, result, checks, assessment] = records
    assert project["id"] == spec["project"] and project["id"] == plan["project"]
    assert spec["id"] == plan["spec"]
    assert plan["revision"] == attempt["revision"]
    assert attempt["task"] in Enum.map(plan["tasks"], & &1["id"])
    assert Enum.all?([result, checks, assessment], &(&1["attempt"] == attempt["id"]))
    assert assessment["output"] == result["reference"]
    assert assessment["evidence"] == checks["reference"]

    assert {:error, _} = JSV.validate(%{plan | "tasks" => []}, schema)
    assert {:error, _} = JSV.validate(%{result | "status" => "expired"}, schema)
    assert {:error, _} = JSV.validate(%{result | "kind" => "evidence"}, schema)
    assert {:error, _} = JSV.validate(%{assessment | "evidence" => result["reference"]}, schema)
  end
end
