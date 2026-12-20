defmodule AgentTalk.Planning.Review do
  @moduledoc "Read-only specification and task summaries shared by the editor and project page."
  require EEx
  alias AgentTalk.Planning.Draft

  def draft(draft, activities) do
    sections =
      for {key, title} <- Draft.fields(:spec),
          key != "spec",
          value = draft.spec[key],
          String.trim(value) != "",
          do: {title, value}

    scenarios = for s <- draft.scenarios, do: {s["id"], Draft.scenario(s)}
    catalog = Map.new(activities)

    tasks =
      for t <- draft.tasks do
        path = List.first(String.split(t["prompts"] || ""))

        %{
          id: t["id"],
          activity: catalog[path],
          target: t["target"],
          objective: t["objective"],
          output: t["output"],
          check: t["check"],
          covers: String.split(t["covers"] || ""),
          deps:
            for(
              dep <- String.split(t["depends_on"] || ""),
              do: {dep, "Requires verified references"}
            )
        }
      end

    example? = AgentTalk.Planning.HistoryExample.can_add_comparison?(draft)
    render(%{sections: sections, scenarios: scenarios, tasks: tasks, example?: example?}, true)
  end

  # Only interpret the literal sections written by Draft.markdown. Other specs remain text.
  def specification(spec) do
    fallback = {[{"Specification text", spec}], []}

    with [intro, cases] <- String.split(spec, "\n\n## Acceptance scenarios\n\n"),
         [header | blocks] <- String.split(intro, "\n\n## "),
         ["# " <> _, "Project: " <> _] <- String.split(header, "\n\n"),
         scenarios = Enum.map(String.split(String.trim_trailing(cases), "\n\n"), &parse_case/1),
         false <- :invalid in scenarios do
      sections =
        for block <- blocks do
          [name | lines] = String.split(block, "\n\n", parts: 2)
          {name, lines |> Enum.join() |> String.replace(~r/^    /m, "")}
        end

      {sections, scenarios}
    else
      _ -> fallback
    end
  end

  defp parse_case(block) do
    with ["    " <> text, "    Tasks:" <> _] <- String.split(block, "\n"),
         [id, _] <- String.split(text, ": MUST ", parts: 2),
         true <- AgentTalk.Plan.label?(id) do
      {id, text}
    else
      _ -> :invalid
    end
  end

  def task(task, catalog, scenarios) do
    desc = task["task_description"]
    # The acceptance text, not the Markdown's possibly stale Tasks line, defines coverage.
    covers = for {id, text} <- scenarios, text in desc["acceptance"], do: id

    summary = %{
      id: task["id"],
      activity: catalog.by_path[hd(task["prompts"])],
      target: task["target"],
      covers: covers,
      objective: nil,
      output: nil,
      check: nil
    }

    case desc["constraints"] do
      ["Inputs: " <> _, "Output: " <> output, _, "Simplify: " <> _, "Retest: " <> _] ->
        %{summary | objective: desc["objective"], output: output, check: desc["check"]}

      _ ->
        summary
    end
  end

  defp h(nil), do: "Not specified"
  defp h(""), do: "Not specified"
  defp h(value), do: Plug.HTML.html_escape(value)
  defp state(value), do: value |> String.replace("_", " ") |> String.capitalize() |> h()

  EEx.function_from_file(:def, :render, Path.join(__DIR__, "review.html.eex"), [:plan, :draft?],
    trim: true
  )
end
