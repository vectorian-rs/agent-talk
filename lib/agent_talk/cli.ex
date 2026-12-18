defmodule AgentTalk.CLI do
  @moduledoc "Submit one request. The server owns execution and completion."
  alias AgentTalk.{Config, Plan}

  def main(args) do
    dispatch(args)
  catch
    {:stop, code, message} ->
      IO.puts(:stderr, message)
      code
  end

  defp hub! do
    port = System.get_env("AGENT_TALK_PORT", "4737")

    unless Regex.match?(~r/\A[0-9]{1,5}\z/, port) and String.to_integer(port) in 1..65535,
      do: usage()

    {:ok, _} = Application.ensure_all_started(:inets)

    case Config.credential() do
      {:ok, token} ->
        {"http://127.0.0.1:#{port}/", token}

      :error ->
        throw({:stop, 1, "Missing or invalid private Agent Talk configuration"})
    end
  end

  defp dispatch(["review"]) do
    IO.puts(post("review-code", %{})["code"])
    0
  end

  defp dispatch([action]) when action in ~w(activate status),
    do: print(post("tasks/" <> action, project!()))

  defp dispatch(["preview", task]) do
    unless Plan.label?(task), do: usage()
    print(post("tasks/preview", Map.put(project!(), :task_id, task)))
  end

  defp dispatch([
         "run-task",
         task,
         "--prompt-pin",
         prompt,
         "--task-pin",
         pin,
         "--request-id",
         key
       ]) do
    unless Plan.label?(task) and Plan.label?(key), do: usage()

    submit(
      "tasks/run",
      Map.merge(project!(), %{task_id: task, task_pin: pin, prompt_pin: prompt, request_id: key})
    )
  end

  defp dispatch(["cancel", id]) do
    unless attempt_id?(id), do: usage()
    post("cancel", %{id: id})
    0
  end

  defp dispatch(["show", id]) do
    unless attempt_id?(id), do: usage()
    print(request(hub!(), "attempts/" <> id, :get, 200))
  end

  defp dispatch(["compose", "--text" | parts]) do
    pack = compose(parts)

    IO.puts(
      "Parts: #{Enum.join(pack["parts"], ", ")}\n\n#{pack["prompt"]}\nDigest: #{pack["digest"]}"
    )

    0
  end

  defp dispatch(["compose" | parts]), do: print(compose(parts))

  defp dispatch(["evidence", id]) do
    unless attempt_id?(id), do: usage()
    print(post("evidence", %{id: id, content: read_text()}))
  end

  defp dispatch(["assess", id, outcome | args]) do
    unless attempt_id?(id) and outcome in ~w(verified failed), do: usage()

    refs =
      case args do
        [] -> %{}
        ["--output", digest, "--evidence", ref] -> %{output: digest, evidence: ref}
        _ -> usage()
      end

    post("assess", Map.merge(refs, %{id: id, outcome: outcome}))
    0
  end

  defp dispatch([mode, project, profile, task | args]) when mode in ["track", "run"] do
    labels = [project, profile, task]
    {parts, opts} = Enum.split_while(args, &(!String.starts_with?(&1, "-")))
    unless Enum.all?(labels, &Plan.label?/1), do: usage()

    payload =
      case {mode, parts, opts} do
        {"track", [], ["--request-id", key]} ->
          %{request_id: key}

        {"run", _, ["--pin", pin, "--request-id", key]} ->
          validate_parts!(parts)
          %{request_id: key, parts: parts, pin: pin, input: read_text()}

        _ ->
          usage()
      end

    unless Plan.label?(payload.request_id), do: usage()
    submit("start", Map.put(payload, :labels, labels))
  end

  defp dispatch(_), do: usage()

  defp project! do
    case AgentTalk.Checkout.discover() do
      {:ok, project} -> project
      _ -> throw({:stop, 1, "Expected agent-talk.toml at the Git worktree root"})
    end
  end

  defp submit(path, payload) do
    response = request(hub!(), path, {:post, payload}, 202)
    unless attempt_id?(response["id"]), do: throw({:stop, 1, "Invalid attempt ID"})
    IO.puts(response["id"])
    0
  end

  defp attempt_id?(id), do: is_binary(id) and Regex.match?(~r/\A[a-f0-9]{32}\z/, id)

  defp compose(parts) do
    validate_parts!(parts)
    post("compose", parts)
  end

  defp validate_parts!(parts) do
    if parts == [] or Enum.any?(parts, &(&1 == "" or String.starts_with?(&1, "-"))), do: usage()
  end

  defp print(value) do
    IO.puts(JSON.encode!(value))
    0
  end

  defp read_text do
    :ok = :io.setopts(encoding: :latin1)
    text = IO.binread(:stdio, 65_537)

    unless is_binary(text) and byte_size(text) <= 65_536 and String.valid?(text) and
             String.trim(text) != "" do
      usage()
    end

    text
  end

  defp post(path, data), do: request(hub!(), path, {:post, data}, 200)

  defp request({url, token}, path, action, status) do
    headers = [{~c"authorization", ~c"Bearer #{token}"}]
    target = String.to_charlist(url <> path)

    {method, request} =
      case action do
        :get -> {:get, {target, headers}}
        {:post, data} -> {:post, {target, headers, ~c"application/json", JSON.encode!(data)}}
      end

    opts = [timeout: 5000, autoredirect: false, autoretry: 0]

    with {:ok, {{_, ^status, _}, _, body}} <-
           :httpc.request(method, request, opts, body_format: :binary),
         {:ok, response} when is_map(response) <- JSON.decode(body) do
      response
    else
      {:ok, {{_, 422, _}, _, _}} when path == "assess" ->
        throw({:stop, 1, "This task supplies another task. Provide --output and --evidence."})

      _ ->
        throw({:stop, 1, "Hub request failed: #{path}"})
    end
  catch
    :exit, _ -> throw({:stop, 1, "Hub request failed: #{path}"})
  end

  defp usage do
    throw(
      {:stop, 64,
       """
       agent-talk track PROJECT PROFILE TASK --request-id ID
       agent-talk activate
       agent-talk status
       agent-talk preview TASK
       agent-talk run-task TASK --prompt-pin DIGEST --task-pin PIN --request-id ID
       agent-talk cancel ATTEMPT
       agent-talk show ATTEMPT
       agent-talk review
       agent-talk evidence ATTEMPT < checks.txt
       agent-talk assess ATTEMPT verified|failed [--output REF --evidence REF]
       agent-talk compose [--text] ACTIVITY|@PROFILE [PART...]
       agent-talk run PROJECT PROFILE TASK ACTIVITY|@PROFILE [PART...] --pin DIGEST --request-id ID < task.md
       """}
    )
  end
end
