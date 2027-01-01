defmodule AgentTalk.Runs do
  @moduledoc "Continue one ordered workflow in its original worktree, one approval at a time."
  alias AgentTalk.{History, Input}

  def preview!(preview, run) do
    preview = attach!(preview, run)
    next = preview[:progress] && preview.progress.next

    if next && preview.tasks[next]["executor"] == "agent" do
      put_in(
        preview.inputs[next],
        Input.preview(preview, next, options(preview.progress, preview.tasks[next]))
      )
    else
      preview
    end
  end

  def attach!(preview, nil), do: preview

  def attach!(preview, value) do
    unless is_binary(value) and Regex.match?(~r/\A[1-9][0-9]{0,17}\z/, value),
      do: raise(ArgumentError, "Invalid plan run")

    run = String.to_integer(value)
    attempts = History.progress(preview.root, run)
    last = List.last(attempts)

    unless last && Enum.all?(attempts, &(&1.worktree == preview.root and &1.run == last.run)),
      do: raise(ArgumentError, "No matching workflow run in this worktree")

    snapshot = Map.merge(preview, %{project: preview.root, id: preview.plan["id"]})
    History.confirm_plan!(preview.root, run, snapshot)
    progress = next_step(preview, attempts, last)

    Map.put(
      preview,
      :progress,
      Map.merge(progress, %{run: run, last: last.id, attempts: attempts})
    )
  end

  defp next_step(preview, attempts, last) do
    steps = Enum.reject(preview.workflows[last.workflow].order, &preview.tasks[&1]["recovery"])
    {next, status} = transition(preview.tasks, steps, last)
    recent = Enum.reverse(attempts)
    previous = Enum.find(recent, &(&1.task == next))

    if previous && previous.count >= preview.tasks[next]["max_attempts"] do
      %{next: nil, status: "Attempt limit reached for #{next}"}
    else
      # Rechecks refer to the failure that caused this pass, but only the
      # correction itself receives the findings as retry instructions.
      %{
        next: next,
        status: status,
        trigger: if(previous, do: Enum.find(recent, &(&1.verdict == "ERR")).id),
        feedback: if(last.verdict == "ERR", do: findings(last)),
        previous_output: previous && previous.output
      }
    end
  end

  # Plan expansion turns each workflow's task list into a chain. A failure
  # may rewind that chain, never skip forward over an unmet prerequisite.
  defp transition(_, steps, %{verdict: "OK", task: id}) do
    case Enum.drop_while(steps, &(&1 != id)) do
      [_, next | _] -> {next, "Ready"}
      [_] -> {nil, "Workflow complete"}
    end
  end

  defp transition(tasks, steps, %{verdict: "ERR", task: id}) do
    target = tasks[id]["on_failure"]

    if target == id or target in Enum.take_while(steps, &(&1 != id)),
      do: {target, "Correction ready"},
      else: {nil, "Stopped after failure"}
  end

  defp transition(_, _, _), do: {nil, "Running"}

  defp findings(%{verdict: "ERR", reason: nil, output: out} = a) when out in [nil, ""],
    do: "#{a.task} failed with exit code #{a.code} and no output."

  defp findings(%{reason: "Agent returned ERR", output: output}), do: output
  defp findings(a), do: Enum.reject([a.reason, a.output], &(&1 in [nil, ""])) |> Enum.join("\n")

  def options(p, task) do
    evidence =
      if "evidence" in (task["context"] || []) do
        Enum.map_join(p.attempts, "\n\n", fn a ->
          "Attempt ##{a.id}: #{a.task} · #{a.verdict}\n#{findings(a)}\n#{a.diff}"
        end)
      end

    [
      trigger: p.trigger,
      feedback: p.feedback,
      evidence: evidence,
      previous_output: p.previous_output
    ]
  end
end
