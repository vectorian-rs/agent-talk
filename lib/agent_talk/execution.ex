defmodule AgentTalk.Execution do
  @moduledoc "Resolve one planned task. Only the server can supply policy and input bindings."
  alias AgentTalk.{Checkout, Config, Prompts, Store}

  def preview(config, id, project, status, task) do
    with {:ok, job} <- resolve(config, id, project, status, task) do
      if Store.available?(job.execution.bindings),
        do: {:ok, job.preview},
        else: {:unavailable, job.preview}
    end
  end

  def approval(project, task, pin) do
    case project.approvals[task] do
      %{"pin" => ^pin, "id" => approval} -> {:ok, approval}
      _ -> :error
    end
  end

  # Resolve inside Store only for a new request. Recovery must not depend on today's plan.
  def submit(config, project, req) do
    %{
      "project_id" => id,
      "task_id" => task,
      "request_id" => key,
      "task_pin" => pin,
      "prompt_pin" => prompt
    } = req

    Store.submit(key, Config.pin(config, id, {:task, req}), fn status ->
      with {:ok, %{preview: %{task_pin: ^pin, prompt_pin: ^prompt}} = job} <-
             resolve(config, id, project, status.(id), task),
           {:ok, approval} <- approval(project, task, pin) do
        {:ok, put_in(job, [:execution, :approval], approval)}
      else
        _ -> :error
      end
    end)
  end

  def resolve(config, id, project, status, task) do
    {plan, pack} = Checkout.resolve!(id, project, config.catalog, task)
    true = Checkout.matches?(plan, status)
    request = Map.take(pack.definition, ~w(harness model tools target))

    [{name, profile}] =
      for {name, %{"task" => policy} = command} <- project.profiles,
          Map.delete(policy, "version") == request,
          do: {name, command}

    with {:ok, bindings} <- bind(status, pack.depends_on, project.bindings[task] || %{}) do
      guidance = instructions(project.directory, pack)
      input = render(pack, guidance, bindings)
      true = byte_size(input) <= 65_536
      manifest = Prompts.manifest(pack)
      refs = for {path, bytes} <- guidance, do: %{path: path, pin: Config.pin(config, id, bytes)}

      metadata = %{
        profile: name,
        permissions: profile["task"],
        pi: profile["pi"],
        bindings: bindings,
        revision: status["revision"],
        commit: plan["commit"],
        instructions: refs,
        renderer: pack.task_renderer,
        stdin: Config.pin(config, id, input)
      }

      pin =
        Config.pin(
          config,
          id,
          {plan, project.directory, task, pack.definition, manifest, profile, metadata}
        )

      execution = Map.put(metadata, :task_pin, pin)

      preview =
        Map.merge(execution, %{
          id: task,
          prompt: pack.prompt,
          prompt_pin: pack.digest,
          task: pack.definition,
          manifest: manifest,
          input: input
        })

      {:ok,
       %{
         labels: [id, name, task],
         command: profile,
         manifest: manifest,
         execution: execution,
         preview: preview,
         task: JSON.encode!(pack.definition),
         input: input,
         directory: project.directory,
         revision: status["revision"],
         tree: pack.tree
       }}
    else
      :error ->
        # No execution or task pin exists until every dependency is bound.
        {:unbound,
         %{
           profile: name,
           permissions: profile["task"],
           task: request,
           manifest: Prompts.manifest(pack),
           prompt_pin: pack.digest,
           task_pin: nil
         }}
    end
  rescue
    _ -> :error
  end

  defp bind(status, deps, selected) do
    true = map_size(selected) == length(deps)

    bindings =
      for dep <- deps do
        id = Map.fetch!(selected, dep)
        task = Enum.find(status["tasks"], &(&1["id"] == dep))

        %{"state" => "finished", "outcome" => "verified", "output" => out, "evidence" => ref} =
          Enum.find(task["attempts"], &(&1["id"] == id))

        true = is_binary(out) and is_binary(ref)
        %{task: dep, attempt: id, output: out, evidence: ref}
      end

    {:ok, bindings}
  rescue
    _ -> :error
  end

  defp instructions(dir, pack) do
    context = pack.definition["task_description"]["context"] || []

    paths =
      for {name, _} <- pack.tree,
          Path.basename(name) == "AGENTS.md",
          name == "AGENTS.md" or
            Enum.any?(context, &String.starts_with?(&1, Path.dirname(name) <> "/")),
          do: name

    for path <- Enum.sort_by(paths, &{length(Path.split(&1)), &1}) do
      bytes = Checkout.file!(dir, pack.tree, path)
      true = String.valid?(bytes)
      {path, bytes}
    end
  end

  defp render(pack, guidance, bindings) do
    rules =
      for {path, bytes} <- guidance,
          do: "# " <> path <> "\n\n" <> String.trim_trailing(bytes, "\n")

    refs =
      for b <- bindings,
          do: "Input #{b.task}: attempt #{b.attempt}, output #{b.output}, evidence #{b.evidence}"

    task = AgentTalk.TaskDefinition.render(pack.definition)

    spec = "# Specification\n\n" <> String.trim_trailing(pack.spec, "\n")
    Enum.join([String.trim_trailing(pack.prompt, "\n"), spec] ++ rules ++ refs ++ [task], "\n\n")
  end
end
