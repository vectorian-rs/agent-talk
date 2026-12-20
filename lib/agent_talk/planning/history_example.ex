defmodule AgentTalk.Planning.HistoryExample do
  @moduledoc "Editable proposal for reviewing prompt execution history, not a runnable profile."

  def start(source, project) do
    target = project.guidance["targets"] |> Map.keys() |> Enum.min()

    spec = %{
      "spec" => "prompt-history",
      "request" =>
        "Prompt execution history: see what happened on earlier runs after changing a prompt.",
      "behavior" =>
        "Filter attempts by activity, inspect the original version and findings, and compare command exits with independent decisions.",
      "findings" =>
        "Attempts record a prompt version. An assessment is separate from the command exit.",
      "constraints" =>
        "Use existing attempts. No new trials, rankings or automatic prompt changes.",
      "decisions" => "Show the recorded version, never substitute the current prompt.",
      "verification" =>
        "Compare two exit-0 attempts with opposite independent decisions. Check an unassessed attempt too.",
      "questions" => ""
    }

    scenarios = [
      scenario(
        "R1",
        "list previous attempts newest first",
        "I choose an activity",
        "only matching attempts in this project appear"
      ),
      scenario(
        "R2",
        "preserve the exact prompt version",
        "I open an older attempt after a new publication",
        "I see the version used at execution"
      ),
      scenario(
        "R3",
        "show the decision and available findings",
        "I inspect a result",
        "missing decisions read Unassessed"
      ),
      scenario(
        "R4",
        "distinguish command exit from assessment",
        "I compare two successful commands",
        "I can tell which passed independent review and which failed"
      )
    ]

    tasks = [
      task(
        target,
        "T1",
        "R1 R2",
        "",
        "List attempts by activity and link to their recorded versions",
        "Project history list with a version link per attempt",
        "Publish a new version and confirm the older link still opens the original. Check project isolation and newest-first order."
      ),
      task(
        target,
        "T2",
        "R3",
        "T1",
        "Show review findings on an attempt",
        "Decision and available findings, or Unassessed",
        "Inspect assessed and unassessed fixtures. Confirm no decision is inferred from exit 0."
      )
    ]

    %{source: source, spec: spec, scenarios: scenarios, tasks: tasks}
  end

  def can_add_comparison?(draft) do
    draft.spec["spec"] == "prompt-history" and Enum.map(draft.tasks, & &1["id"]) == ~w(T1 T2) and
      Enum.any?(draft.scenarios, &(&1["id"] == "R4"))
  end

  def comparison(target) do
    task(
      target,
      "T3",
      "R4",
      "T1 T2",
      "Compare command exits and assessments in the same list",
      "Separate Exit and Assessment columns for each attempt",
      "Compare two exit-0 rows. One must show Verified and the other Failed without opening either attempt."
    )
  end

  defp scenario(id, must, condition, result),
    do: %{"id" => id, "must" => must, "when" => condition, "then" => result}

  defp task(target, id, covers, deps, objective, output, check) do
    %{
      "id" => id,
      "covers" => covers,
      "depends_on" => deps,
      "objective" => objective,
      "output" => output,
      "check" => check,
      "context" => "agent-talk.toml",
      "inputs" =>
        if(deps == "",
          do: "Fixture attempt records",
          else: "Verified fixture and evidence references from #{deps}"
        ),
      "constraints" => "Use recorded data only",
      "simplify" => "Reuse existing display labels",
      "retest" => "Repeat the scenario checks with scripts disabled",
      "target" => target,
      "harness" => "example",
      "model" => "example",
      "tools" => "",
      "prompts" => "build/f4ab56405069-implement-frontend.md"
    }
  end
end
