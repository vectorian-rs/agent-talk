defmodule AgentTalk.Input do
  @moduledoc "Assemble one fresh attempt from a resolved plan without running or recording it."
  alias AgentTalk.Plan

  @external_resource Path.expand("../../docs/plans.md", __DIR__)
  @contract @external_resource
            |> File.read!()
            |> String.split("## Candidate format\n")
            |> Enum.fetch!(1)
            |> String.split("\n## ")
            |> hd()
            |> String.trim()

  def preview(plan, id) do
    {:ok, assemble!(plan, id)}
  rescue
    error in [ArgumentError, File.Error] -> {:error, Exception.message(error)}
  end

  @doc "Re-read requested files. Supply :evidence and retry :feedback as exact text, never session state."
  def assemble!(preview, id, opts \\ []) do
    task = preview.tasks[id]
    unless task["executor"] == "agent", do: raise(ArgumentError, "expected an agent task")
    prompts = task["prompts"]

    count = length(prompts)

    instructions =
      for {prompt, i} <- Enum.with_index(prompts, 1) do
        role = if i == count, do: "Primary prompt", else: "Additional prompt"
        instruction!(preview.root, prompt, role, i)
      end

    files = Enum.map(task["files"], &selection!(preview.root, &1))

    named =
      for name <- Map.get(task, "context", []) do
        data("Context", name, context!(name, preview.definitions, opts))
      end

    feedback =
      case opts[:feedback] do
        nil -> []
        findings -> [data("Feedback", "Retry findings", findings)]
      end

    parts =
      instructions ++
        [assignment(preview.plan, task, id)] ++
        files ++ named ++ feedback ++ [result(task["output"])]

    render(parts, Enum.map(prompts, & &1["sha256"]))
  end

  defp instruction!(root, prompt, role, i) do
    path = prompt["file"]
    bytes = if path, do: Plan.input_file!(root, path), else: prompt["text"]
    digest = hash(bytes)

    if digest != prompt["sha256"] or
         (is_binary(path) and not String.ends_with?(path, "-#{binary_part(digest, 0, 12)}.md")),
       do: raise(ArgumentError, "prompt #{i}: SHA-256 mismatch")

    if String.trim(bytes) == "", do: raise(ArgumentError, "blank prompt #{i}")

    prefix = if i == 1, do: "## Instructions\n\n", else: ""
    {prefix, bytes, "", %{kind: role, source: path || "inline", order: i}}
  end

  defp assignment(plan, task, id) do
    scope =
      case task["write_paths"] do
        [] -> "Scope: read-only"
        paths -> "Write paths:\n" <> bullets(paths)
      end

    goal = task["goal"] || plan["goal"]
    unless is_binary(goal) and String.trim(goal) != "", do: raise(ArgumentError, "missing goal")
    body = "Goal: #{goal}\n\nAcceptance criteria:\n#{bullets(plan["acceptance"])}\n\n#{scope}"
    {"## Assignment: #{id}\n\n", body, "", %{kind: "Assignment", source: id}}
  end

  defp bullets(values), do: Enum.map_join(values, "\n", &"- #{&1}")

  defp selection!(root, file) do
    path = file["path"]
    bytes = Plan.input_file!(root, path)
    meta = %{path: path, source_sha256: hash(bytes)}

    if map_size(file) == 1 do
      data("Context", "#{JSON.encode!(path)} (whole file)", bytes, meta)
    else
      lines = String.split(bytes, ~r/(?<=\n)/, trim: true)
      first = Map.get(file, "start", 1)
      last = Map.get(file, "end", length(lines))

      if first > last or last > length(lines),
        do: raise(ArgumentError, "#{path}: range outside file")

      selected = Enum.slice(lines, first - 1, last - first + 1) |> IO.iodata_to_binary()

      data(
        "Context",
        "#{JSON.encode!(path)} (lines #{first}–#{last})",
        selected,
        Map.merge(meta, %{start: first, end: last})
      )
    end
  end

  defp context!("evidence", _, opts) do
    unless is_binary(opts[:evidence]) and String.trim(opts[:evidence]) != "",
      do: raise(ArgumentError, "Requested evidence is unavailable.")

    opts[:evidence]
  end

  defp context!("tasks", definitions, _) do
    for {_, {_, _, steps, recovery}} <- definitions,
        {name, executor, _, settings} <- steps ++ recovery,
        into: %{} do
      # An explicitly empty prompt list is the same definition as an omitted one.
      settings =
        if settings["additional_prompts"] == [],
          do: Map.delete(settings, "additional_prompts"),
          else: settings

      {name, Map.put(settings, "executor", executor)}
    end
  end

  defp context!("workflows", definitions, _) do
    for {name, {phase, settings, steps, recovery}} <- definitions, into: %{} do
      routes =
        for {task, _, target, _} <- steps ++ recovery, target, into: %{}, do: {task, target}

      {name,
       Map.merge(settings, %{
         "phase" => phase,
         "tasks" => Enum.map(steps, &elem(&1, 0)),
         "recovery" => Enum.map(recovery, &elem(&1, 0)),
         "on_failure" => routes
       })}
    end
  end

  defp data(kind, source, bytes, meta \\ %{}) do
    bytes = if is_map(bytes), do: JSON.encode!(bytes), else: bytes

    longest =
      Regex.scan(~r/`+/, bytes) |> Enum.reduce(2, fn [run], n -> max(n, byte_size(run)) end)

    fence = String.duplicate("`", longest + 1)
    suffix = if String.ends_with?(bytes, "\n"), do: fence, else: "\n" <> fence

    {"## #{kind}: #{source} (data)\n\n#{fence}\n", bytes, suffix,
     Map.merge(meta, %{kind: kind, source: source})}
  end

  defp result(output) do
    contract =
      case output do
        nil -> ""
        "execution-plans" -> "\n\n" <> @contract
        _ -> raise ArgumentError, "unknown result contract"
      end

    {"## Result\n\n", "Return OK or ERR and a one-sentence summary first." <> contract, "",
     %{kind: "Result", source: output || "default"}}
  end

  # Offsets address payloads only, excluding Markdown labels, separators and fences.
  defp render(parts, hashes) do
    separator = "\n\n"

    {chunks, {_, entries}} =
      Enum.map_reduce(parts, {0, []}, fn {prefix, bytes, suffix, meta}, {pos, acc} ->
        unless String.valid?(bytes) and not String.contains?(bytes, <<0>>),
          do: raise(ArgumentError, "expected UTF-8 text")

        offset = pos + byte_size(prefix)
        entry = Map.merge(meta, %{offset: offset, length: byte_size(bytes), sha256: hash(bytes)})

        {[prefix, bytes, suffix],
         {offset + byte_size(bytes) + byte_size(suffix) + byte_size(separator), [entry | acc]}}
      end)

    markdown = chunks |> Enum.intersperse(separator) |> IO.iodata_to_binary()

    %{
      markdown: markdown,
      sha256: hash(markdown),
      prompt_hashes: hashes,
      manifest: Enum.reverse(entries)
    }
  end

  defp hash(bytes), do: :crypto.hash(:sha256, bytes) |> Base.encode16(case: :lower)
end
