defmodule AgentTalk.ContractsTest do
  use ExUnit.Case, async: true

  defp examples(path) do
    for [_, json] <- Regex.scan(~r/~~~json\n(.*?)\n~~~/s, File.read!(path)),
        do: JSON.decode!(json)
  end

  test "documented task files match the examples and preview in plan order" do
    tasks = examples("docs/tasks.md")
    assert Enum.map(tasks, & &1["id"]) == ~w(AUTH-1 AUTH-4)
    paths = for id <- ~w(AUTH-1 AUTH-2 AUTH-3 AUTH-4), do: "examples/auth/#{id}.json"

    for task <- tasks do
      id = task["id"]
      assert task == JSON.decode!(File.read!("examples/auth/#{id}.json"))
      args = ["examples/auth/project.json", id | paths]
      preview = ExUnit.CaptureIO.capture_io(fn -> Mix.Tasks.Task.Preview.run(args) end)
      assert preview =~ "# Task #{id} (app)"
    end
  end

  test "review examples bind outcomes and evidence to the right subject" do
    schema = File.read!("priv/schemas/review-v1.schema.json") |> JSON.decode!() |> JSV.build!()
    [task, spec] = examples("docs/contracts.md")
    update = %{task | "outcome" => "UPDATE", "findings" => ["Prevent concurrent reuse."]}

    for review <- [
          task,
          spec,
          update,
          %{spec | "outcome" => "PASS", "findings" => [], "evidence" => ["All scenarios passed."]}
        ] do
      assert {:ok, _} = JSV.validate(review, schema)
    end

    for invalid <- [
          %{update | "outcome" => "FAIL"},
          %{spec | "outcome" => "UPDATE"},
          %{task | "subject" => spec["subject"]},
          %{spec | "subject" => task["subject"]},
          put_in(task["subject"]["artifact"], "latest"),
          put_in(spec["subject"]["candidate"], "main"),
          put_in(spec["subject"]["specification"], "sign-in"),
          %{task | "evidence" => []},
          Map.delete(spec, "evidence"),
          %{update | "findings" => [" "]},
          %{spec | "findings" => []}
        ] do
      assert {:error, _} = JSV.validate(invalid, schema)
    end
  end
end
