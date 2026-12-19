defmodule AgentTalk.TaskDefinition do
  @moduledoc "Local v1 task previews and report validation. No authority or execution."
  alias AgentTalk.{Plan, Prompts}

  def validate_set!(catalog, project, tasks) do
    select!(catalog, project, tasks, hd(tasks)["id"])
    :ok
  end

  defp select!(catalog, project, tasks, id) do
    Plan.validate_project!(catalog, project)
    schema = schema!("task")

    Plan.select!(tasks, id, fn task, index ->
      validate!(task, schema, "task #{index}")
      compose!(catalog, project, task, index)
    end)
  end

  def preview!(catalog, project, tasks, id) do
    {task, deps, pack} = select!(catalog, project, tasks, id)

    Map.merge(pack, %{
      id: id,
      target: task["target"],
      depends_on: deps,
      harness: task["harness"],
      model: task["model"],
      tools: task["tools"],
      task_renderer: "task-v1",
      input: String.trim_trailing(pack.prompt, "\n") <> "\n\n" <> render(task)
    })
  end

  def report!(bytes) do
    bytes |> Prompts.decode_unique!() |> validate!(schema!("report"), "report")
  end

  defp schema!(name) do
    Application.app_dir(:agent_talk, "priv/schemas/#{name}-v1.schema.json")
    |> File.read!()
    |> Prompts.decode_unique!()
    |> JSV.build!()
  end

  defp validate!(data, schema, label) do
    case JSV.validate(data, schema) do
      {:ok, _} ->
        data

      {:error, error} ->
        %{details: [detail | _]} = JSV.normalize_error(error)

        raise ArgumentError,
              "invalid #{label} at #{detail.instanceLocation}: #{hd(detail.errors).message}"
    end
  end

  defp compose!(catalog, project, task, index) do
    stacks = project["targets"][task["target"]]

    keys =
      for path <- task["prompts"] do
        catalog.by_path[path] ||
          raise ArgumentError, "prompt not in pinned catalog at task #{index}"
      end

    allowed = fn
      "stacks/" <> name -> name in stacks
      "tooling/" <> name -> name in project["tools"]
      _ -> true
    end

    unless is_list(stacks) and Enum.all?(keys, allowed),
      do: raise(ArgumentError, "invalid target or guidance at task #{index}")

    case Prompts.compose(catalog, keys) do
      {:ok, pack} -> pack
      :error -> raise ArgumentError, "unknown or incompatible prompts at task #{index}"
    end
  end

  def render(task) do
    desc = task["task_description"]

    sections =
      for key <- ~w(context constraints acceptance), items = desc[key] do
        "## " <> String.capitalize(key) <> "\n\n" <> Enum.map_join(items, "\n", &("- " <> &1))
      end

    header = "# Task #{task["id"]} (#{task["target"]})"

    Enum.join([header, desc["objective"]] ++ sections ++ ["## Check", desc["check"]], "\n\n") <>
      "\n"
  end
end
