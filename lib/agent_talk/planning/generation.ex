defmodule AgentTalk.Planning.Generation do
  @moduledoc "Preview, submit and explicitly import a retained proposal for the current draft."
  alias AgentTalk.{Plan, Prompts, Store, TaskDefinition}
  alias AgentTalk.Planning.Draft

  @parts %{"spec" => "plan/create-spec", "plan" => "@plan"}
  @limit 24

  def profiles(project) do
    for {name, command} <- Enum.sort(project.profiles),
        not Map.has_key?(command, "task"),
        is_nil(command["report"]),
        "output" in (command["retain"] || []),
        do: name
  end

  def submit(action, draft, ctx) do
    %{feature: feature, spec: spec} = draft
    profile = feature["profile"]
    id = spec["spec"]

    with ["generate", kind, op | args] <- String.split(action, ":"),
         true <- kind in ["spec", "plan"],
         true <- profile in profiles(ctx.project),
         true <-
           Plan.label?(id) and byte_size(id) <= 37 and feature["name"] not in [nil, ""] and
             spec["request"] != "",
         [] <- if(kind == "plan", do: Draft.spec_errors(draft), else: []),
         {:ok, pack} <- Prompts.compose(ctx.catalog, [@parts[kind]]) do
      common = %{
        project: ctx.project_id,
        source: draft.source,
        name: feature["name"],
        feature_id: id,
        request: spec["request"],
        context: feature["context"] || "",
        project_settings: ctx.project.guidance
      }

      input = JSON.encode!(Map.merge(common, inputs(kind, draft, ctx)))

      if byte_size(input) > 65_536 do
        {:error,
         "Shorten the input. Generation accepts up to 65,536 bytes including supplied references."}
      else
        request = %{
          "labels" => [ctx.project_id, profile, "create-" <> kind],
          "parts" => [@parts[kind]],
          "pin" => pack.digest,
          "input" => input
        }

        dispatch(op, args, kind, request, Prompts.with_input(pack, input), draft, ctx)
      end
    else
      [_ | _] = errors ->
        {:error, errors}

      _ ->
        {:error,
         "Enter a feature name, a valid ID (up to 37 characters), a request and a profile retaining output."}
    end
  end

  defp inputs("spec", draft, _), do: %{spec_path: ".agent-talk/specs/#{draft.spec["spec"]}.md"}

  defp inputs("plan", draft, ctx) do
    policies =
      for {_, %{"task" => policy}} <- Enum.sort(ctx.project.profiles),
          do: Map.take(policy, ~w(target harness model tools))

    %{
      specification: draft.spec,
      acceptance: Enum.map(draft.scenarios, &Draft.scenario/1),
      task_ids: for(i <- 1..@limit, do: Draft.task_id(draft, i)),
      task_profiles: policies,
      task_schema:
        Application.app_dir(:agent_talk, "priv/schemas/task-v1.schema.json")
        |> File.read!()
        |> JSON.decode!(),
      prompt_paths: ctx.catalog.by_path |> Map.keys() |> Enum.sort()
    }
  end

  defp dispatch("preview", [], kind, request, stdin, _, ctx) do
    nonce = Base.encode16(:crypto.strong_rand_bytes(12), case: :lower)
    pin = preview_pin(ctx, nonce, request)
    {:preview, kind, stdin, "generate:#{kind}:run:#{nonce}:#{pin}"}
  end

  defp dispatch("run", [nonce, pin], kind, request, _, _, ctx) do
    if Plan.label?(nonce) and pin == preview_pin(ctx, nonce, request) do
      case ctx.start.(Map.put(request, "request_id", nonce)) do
        {:accepted, attempt} ->
          {:started, kind, attempt}

        :conflict ->
          {:error, "Busy or conflicting request. Check Review before starting another run."}

        _ ->
          {:error, "Could not start generation. Check the execution profile."}
      end
    else
      {:error, "Inputs changed. Preview again before running."}
    end
  end

  defp dispatch("import", [attempt], kind, request, stdin, draft, ctx)
       when byte_size(attempt) == 32 do
    profile = draft.feature["profile"]
    pin = ctx.pin.(stdin)
    digest = request["pin"]

    with %{
           state: "finished",
           exit: 0,
           pi: pi,
           outcome: outcome,
           execution: %{"profile" => ^profile, "stdin" => ^pin},
           manifest: %{"digest" => ^digest},
           artifacts: %{"output" => %{status: "available", content: bytes}}
         } <- Store.details(attempt),
         true <- outcome != "failed" and (is_nil(pi) or pi["complete"] == true) do
      import_result(kind, bytes, draft, ctx)
    else
      _ ->
        {:error,
         "No matching successful retained result yet. Check Review for completion or failure. Keep the original inputs to import."}
    end
    |> case do
      {:error, message} -> {:error, message, {:started, kind, attempt}}
      success -> success
    end
  end

  defp dispatch(_, _, _, _, _, _, _), do: {:error, "Preview again before running."}
  defp preview_pin(ctx, nonce, request), do: binary_part(ctx.pin.({nonce, request}), 0, 32)

  defp import_result(kind, bytes, draft, ctx) do
    updated = decode(kind, Prompts.decode_unique!(bytes), draft, ctx)
    true = byte_size(JSON.encode!(updated)) <= 131_072
    {:ok, updated}
  rescue
    _ in [
      ArgumentError,
      MatchError,
      FunctionClauseError,
      KeyError
    ] ->
      {:error,
       "Invalid generated #{kind} output. Review the retained result. The draft is unchanged."}
  end

  defp decode("spec", %{"scenarios" => rows} = result, draft, _)
       when is_list(rows) and length(rows) in 1..@limit do
    spec = Map.merge(Map.take(draft.spec, ~w(spec request)), Map.drop(result, ["scenarios"]))
    false = Map.has_key?(result, "spec") or Map.has_key?(result, "request")

    updated = %{
      draft
      | spec: row!(spec, :spec),
        scenarios: Enum.map(rows, &row!(&1, :scenarios)),
        tasks: []
    }

    [] = Draft.spec_errors(put_in(updated.spec["questions"], ""))
    updated
  end

  defp decode("plan", tasks, draft, ctx) when is_list(tasks) and length(tasks) in 1..@limit do
    TaskDefinition.validate_set!(ctx.catalog, ctx.project.guidance, tasks)
    scenarios = Map.new(draft.scenarios, &{Draft.scenario(&1), &1["id"]})

    rows =
      for {task, i} <- Enum.with_index(tasks, 1) do
        true = task["id"] == Draft.task_id(draft, i)
        row!(Draft.task_row(task, scenarios), :tasks)
      end

    %{draft | tasks: rows}
  end

  defp row!(row, group) do
    true = is_map(row) and map_size(row) == length(Draft.fields(group))

    for {key, _} <- Draft.fields(group), into: %{} do
      true = is_binary(row[key])
      value = String.trim(row[key])
      true = byte_size(value) <= 4096 and not String.contains?(value, <<0>>)
      true = not Draft.required?(key) or value != ""
      false = group == :scenarios and String.contains?(value, ["\r", "\n"])
      {key, value}
    end
  end
end
