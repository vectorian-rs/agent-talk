defmodule AgentTalk.API do
  alias AgentTalk.{Attempt, Command, History, Plan, Project, Runs}

  def project!, do: Project.load!()
  def catalog!, do: Plan.catalog!(File.cwd!())
  def attempt(id), do: History.get(File.cwd!(), id)

  def plan!(spec, plan, run) do
    File.cwd!() |> Plan.preview!(spec, plan) |> Runs.preview!(run)
  end

  def project_view(project) do
    phases =
      for {phase, children} <- project.phases do
        workflows =
          for {name, settings, steps, recovery} <- children do
            tasks =
              for {id, _, _, _} = step <- steps do
                preview = if Plan.ready?(steps, id), do: Command.preview(project, name, id)
                configured_task(step, preview)
              end

            %{
              id: name,
              settings: settings,
              tasks: tasks,
              recovery: Enum.map(recovery, &configured_task(&1, nil))
            }
          end

        %{id: phase, workflows: workflows}
      end

    %{worktree: project.root, settings: project.settings, phases: phases}
  end

  defp configured_task({id, executor, target, settings}, preview) do
    %{id: id, executor: executor, on_failure: target, settings: settings, preview: preview}
  end

  def catalog_view(groups) do
    for {spec, plans} <- groups do
      entries =
        for plan <- plans,
            do: %{id: plan["id"], goal: plan["goal"], blocked_by: plan["blocked_by"] || []}

      %{spec: spec, plans: entries}
    end
  end

  def plan_view(plan) do
    progress = plan[:progress]
    tasks = for id <- plan.order, do: task_view(plan, id, progress)

    view = %{
      spec: plan.spec,
      plan: plan.plan,
      worktree: plan.root,
      prerequisites: plan.prerequisites,
      tasks: tasks
    }

    if progress do
      attempts =
        Enum.map(
          progress.attempts,
          &Map.take(&1, ~w(id task count status verdict ms reason code)a)
        )

      Map.merge(view, %{
        plan_run_id: progress.run,
        status: progress.status,
        attempts: attempts,
        next: progress.next,
        feedback: progress[:feedback]
      })
    else
      view
    end
  end

  defp task_view(plan, id, progress) do
    blocked = Attempt.blocked(plan, id)
    result = if !progress || progress.next == id, do: plan.inputs[id]

    {input, reason} =
      case result do
        {:ok, input} -> {input, blocked}
        {:error, error} -> {nil, blocked || error}
        nil -> {nil, blocked}
      end

    preview = unless reason, do: Attempt.digest(plan, id, input)

    Map.merge(Map.drop(plan.tasks[id], ["prompts"]), %{
      id: id,
      input: input,
      blocked: reason,
      preview: preview
    })
  end

  def attempt_view(%{plan: nil} = attempt), do: attempt

  def attempt_view(%{plan: plan} = attempt) do
    Map.merge(attempt, %{
      spec: plan.spec,
      plan: plan.id,
      plan_run_id: plan.run,
      task: attempt.workflow <> "." <> attempt.task,
      revision: plan.revision,
      revision_hash: plan.revision_hash,
      files: plan.files,
      file_hashes: plan.file_hashes
    })
  end

  def poll(uuid), do: History.poll(File.cwd!(), uuid)

  # The worker owns the worktree lock, not the short-lived HTTP request.
  # Acknowledge only after the attempt and its polling handle commit together.
  def run!(fields) do
    caller = self()

    {pid, ref} =
      spawn_monitor(fn ->
        started = fn uuid, id ->
          History.watch_submission(File.cwd!(), uuid)
          send(caller, {self(), uuid, id})
        end

        try do
          case execute(fields, started) do
            id when is_integer(id) -> :ok
            rejection -> exit(rejection)
          end
        rescue
          error in [ArgumentError, File.Error] -> exit({:rejected, error})
        end
      end)

    receive do
      {^pid, uuid, id} ->
        Process.demonitor(ref, [:flush])
        {:accepted, uuid, id}

      {:DOWN, ^ref, :process, ^pid, reason} when reason in [:invalid, :busy] ->
        reason

      {:DOWN, ^ref, :process, ^pid, {:rejected, error}} ->
        raise error

      {:DOWN, ^ref, :process, ^pid, reason} ->
        exit(reason)
    end
  end

  defp execute([{"preview", digest}, {"task", task}, {"workflow", workflow}], started)
       when is_binary(digest),
       do: Command.run!(File.cwd!(), workflow, task, digest, started)

  defp execute([{"plan", plan}, {"preview", digest}, {"spec", spec}, {"task", id}], started),
    do: Attempt.run!(File.cwd!(), spec, plan, id, digest, started: started)

  defp execute(
         [{"plan", plan}, {"preview", digest}, {"run", run}, {"spec", spec}, {"task", id}],
         started
       )
       when is_binary(run),
       do: Attempt.run!(File.cwd!(), spec, plan, id, digest, plan_run: run, started: started)

  defp execute(_, _), do: :invalid
end
