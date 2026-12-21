defmodule AgentTalk.Planning do
  @moduledoc "Stateless planning handler. The server must resolve the registered project and verify POST origin and CSRF first."
  import Plug.Conn
  require EEx
  alias AgentTalk.Checkout
  alias AgentTalk.Planning.{Draft, Generation}

  @limit 24

  def call(
        %{path_info: ["projects", id, "plan"]} = conn,
        %{project_id: id, project: project, catalog: _, csrf: token} = context
      )
      when is_binary(token) and token != "" do
    conn = put_resp_header(conn, "cache-control", "private, no-store")

    case Checkout.planning_source(id, project) do
      {:ok, source} -> handle(conn, context, source)
      :error -> send_resp(conn, 409, "Cannot verify the registered project at HEAD.")
    end
  end

  def call(conn, _), do: send_resp(conn, 403, "Invalid project.")

  defp handle(%{method: "GET"} = conn, context, source) do
    render(
      conn,
      context,
      %{source: source, spec: %{}, scenarios: [], tasks: [], feature: %{}},
      [],
      200
    )
  end

  defp handle(%{method: "POST", body_params: params} = conn, context, source) do
    with %{"source" => pin, "action" => action, "spec" => spec}
         when is_binary(pin) and is_binary(action) and byte_size(action) <= 80 <- params,
         true <- Regex.match?(~r/\A[a-f0-9]{40}(?:[a-f0-9]{24})?\z/, pin),
         true <-
           Map.keys(params) -- ~w(source action csrf spec tasks scenarios name profile context) ==
             [],
         :ok <- check_row(spec, :spec),
         {:ok, tasks} <- rows(params["tasks"] || %{}, :tasks),
         {:ok, scenarios} <- rows(params["scenarios"] || %{}, :scenarios) do
      feature = Map.take(params, ~w(name profile context))
      draft = %{source: pin, spec: spec, tasks: tasks, scenarios: scenarios, feature: feature}

      cond do
        byte_size(JSON.encode!(draft)) > 131_072 ->
          send_resp(conn, 413, "Reduce draft to 128 KiB.")

        oversized?([feature, spec | tasks ++ scenarios]) ->
          render(conn, context, draft, ["Reduce each field to 4096 bytes."], 413)

        action == "repin:" <> source ->
          render(conn, context, %{draft | source: source}, [], 200)

        source != pin ->
          render(
            conn,
            context,
            draft,
            ["Stale source revision. Review changes at #{source} before updating the pin."],
            409,
            source
          )

        String.starts_with?(action, "generate:") ->
          case Generation.submit(action, normalize(draft), context) do
            {:error, message, result} -> render(conn, context, draft, [message], 422, result)
            {:error, message} -> render(conn, context, draft, List.wrap(message), 422)
            {:ok, updated} -> render(conn, context, updated, [], 200, :imported)
            {:preview, _, _, _} = preview -> render(conn, context, draft, [], 200, preview)
            {:started, _, _} = started -> render(conn, context, draft, [], 202, started)
          end

        action in ~w(validate export) ->
          validate(conn, context, draft, action)

        true ->
          edit(conn, context, draft, action)
      end
    else
      :large ->
        send_resp(
          conn,
          413,
          "Use at most #{@limit} rows per section."
        )

      _ ->
        send_resp(conn, 400, "Malformed planning form.")
    end
  end

  defp handle(conn, _, _), do: send_resp(conn, 405, "Use GET or POST.")

  defp rows(map, group) when is_map(map) and map_size(map) <= @limit do
    rows = for i <- 1..map_size(map)//1, do: map[to_string(i)]

    case Enum.find(Enum.map(rows, &check_row(&1, group)), &(&1 != :ok)) do
      nil -> {:ok, rows}
      error -> error
    end
  end

  defp rows(map, _) when is_map(map), do: :large
  defp rows(_, _), do: :invalid

  defp check_row(row, group) when is_map(row) do
    values = Map.values(row)
    keys = Enum.map(Draft.fields(group), &elem(&1, 0))

    cond do
      Map.keys(row) -- keys != [] -> :invalid
      not Enum.all?(values, &is_binary/1) -> :invalid
      Enum.all?(values, &(String.valid?(&1) and not String.contains?(&1, <<0>>))) -> :ok
      true -> :invalid
    end
  end

  defp check_row(_, _), do: :invalid

  defp oversized?(rows) do
    Enum.any?(rows, fn row -> Enum.any?(row, fn {_, value} -> byte_size(value) > 4096 end) end)
  end

  defp edit(conn, context, draft, action) do
    with [name, op | index] <- String.split(action, ":"),
         true <- name in ~w(scenarios tasks),
         group = String.to_existing_atom(name),
         rows = Map.fetch!(draft, group),
         {:ok, changed, focus} <- change(rows, op, index) do
      render(conn, context, Map.put(draft, group, changed), [], 200, {:focus, group, focus})
    else
      :full -> render(conn, context, draft, ["Use at most #{@limit} rows per section."], 422)
      _ -> send_resp(conn, 400, "Unknown planning action.")
    end
  end

  defp change(rows, "add", []) when length(rows) < @limit,
    do: {:ok, rows ++ [%{}], length(rows) + 1}

  defp change(_, "add", []), do: :full

  defp change(rows, op, [id]) when byte_size(id) <= 2 do
    case Integer.parse(id) do
      {i, ""} when i > 0 and i <= length(rows) and op == "remove" ->
        {:ok, List.delete_at(rows, i - 1), min(i, length(rows) - 1)}

      {i, ""} when i > 1 and i <= length(rows) and op == "up" ->
        {row, rest} = List.pop_at(rows, i - 1)
        {:ok, List.insert_at(rest, i - 2, row), i - 1}

      _ ->
        :error
    end
  end

  defp change(_, _, _), do: :error

  defp normalize(draft) do
    clean = fn row, group ->
      Map.new(Draft.fields(group), fn {key, _} ->
        {key, Map.get(row, key, "") |> String.replace("\r\n", "\n") |> String.trim()}
      end)
    end

    %{
      draft
      | feature:
          Map.new(draft.feature, fn {k, v} ->
            {k, String.trim(String.replace(v, "\r\n", "\n"))}
          end),
        spec: clean.(draft.spec, :spec),
        tasks: Enum.map(draft.tasks, &clean.(&1, :tasks)),
        scenarios: Enum.map(draft.scenarios, &clean.(&1, :scenarios))
    }
  end

  defp validate(conn, context, draft, action) do
    normalized = normalize(draft)

    case Draft.validate(normalized, context) do
      {:error, errors} ->
        render(conn, context, draft, errors, 422)

      {:ok, files} when action == "export" ->
        if Checkout.planning_source(context.project_id, context.project) == {:ok, draft.source} do
          download(conn, files)
        else
          render(
            conn,
            context,
            draft,
            ["Source changed during export. Check the draft again."],
            409
          )
        end

      {:ok, _} ->
        render(conn, context, normalized, [], 200, :valid)
    end
  end

  defp download(conn, files) do
    entries =
      for {path, data} <- files do
        info = %File.Stat{
          type: :regular,
          size: byte_size(data),
          mode: 0o100644,
          uid: 0,
          gid: 0,
          atime: :undefined,
          ctime: :undefined,
          mtime: {{2000, 1, 1}, {0, 0, 0}}
        }

        {String.to_charlist(path), data, File.Stat.to_record(info)}
      end

    {:ok, {_, bytes}} = :zip.create(~c"proposal.zip", entries, [:memory])

    conn
    |> put_resp_content_type("application/zip", nil)
    |> put_resp_header("content-disposition", "attachment; filename=proposal.zip")
    |> send_resp(200, bytes)
  end

  defp render(conn, context, draft, errors, status, result \\ nil) do
    {activities, extras} =
      context.catalog.by_path
      |> Enum.sort_by(&elem(&1, 1))
      |> Enum.split_with(fn {_, key} -> AgentTalk.Prompts.activity?(key) end)

    targets = Map.keys(context.project.guidance["targets"]) |> Enum.sort()

    body =
      form(
        context.project_id,
        context.csrf,
        draft,
        errors,
        result,
        activities,
        extras,
        targets,
        for name <- Generation.profiles(context.project) do
          {name, AgentTalk.View.profile_label(name, context.project.profiles[name]["pi"])}
        end
      )

    conn
    |> put_resp_content_type("text/html")
    |> send_resp(status, AgentTalk.View.project_page(body))
  end

  defp hint(group, key, value, checked) do
    cond do
      byte_size(value) > 4096 ->
        "Shorten this field to 4096 bytes."

      key == "questions" and String.trim(value) != "" ->
        "Unresolved — move decisions into the specification and clear this field."

      not checked ->
        nil

      Draft.required?(key) and String.trim(value) == "" ->
        "Required before export."

      key in ~w(spec id) and not AgentTalk.Plan.label?(String.trim(value)) ->
        "Use 1–40 letters, digits, underscores or hyphens."

      group != :spec and key not in ~w(context covers tools depends_on prompts) and
          String.contains?(String.trim(value), ["\n", "\r"]) ->
        "Use a single line."

      true ->
        nil
    end
  end

  defp h(value), do: Plug.HTML.html_escape(to_string(value))

  EEx.function_from_file(
    :defp,
    :form,
    Path.join(__DIR__, "planning/form.html.eex"),
    [:id, :csrf, :draft, :errors, :result, :activities, :extras, :targets, :profiles],
    trim: true
  )
end
