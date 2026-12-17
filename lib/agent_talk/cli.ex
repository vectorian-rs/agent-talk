defmodule AgentTalk.CLI do
  @moduledoc "Local client. Only labels, prompt selections and results cross the loopback interface."
  alias AgentTalk.{Config, Plan, Prompts, Runner}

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
        System.delete_env("AGENT_TALK_CONFIG")
        {"http://127.0.0.1:#{port}/", token}

      :error ->
        throw({:stop, 1, "Missing or invalid private Agent Talk configuration"})
    end
  end

  defp dispatch(["show", id]) do
    unless attempt_id?(id), do: usage()
    print(post(hub!(), "show", %{id: id}))
  end

  defp dispatch(["compose", "--text" | parts]) do
    pack = compose(parts)

    IO.puts(
      "Parts: #{Enum.join(pack["parts"], ", ")}\n\n#{pack["prompt"]}\nDigest: #{pack["digest"]}"
    )

    0
  end

  defp dispatch(["compose" | parts]), do: print(compose(parts))

  defp dispatch(["assess", id, outcome]) do
    unless attempt_id?(id) and outcome in ~w(verified failed), do: usage()
    post(hub!(), "assess", %{id: id, outcome: outcome})
    0
  end

  defp dispatch(["--pi-json" | args]), do: execute(args, true)
  defp dispatch(args), do: execute(args, false)

  defp attempt_id?(id), do: is_binary(id) and Regex.match?(~r/\A[a-f0-9]{32}\z/, id)

  defp compose(parts) do
    validate_parts!(parts)
    post(hub!(), "compose", parts)
  end

  defp validate_parts!(parts) do
    if parts == [] or Enum.any?(parts, &(&1 == "" or String.starts_with?(&1, "-"))), do: usage()
  end

  defp print(value) do
    IO.puts(JSON.encode!(value))
    0
  end

  defp execute([mode, project, profile, task | args], pi) do
    labels = [project, profile, task]
    unless Enum.all?(labels, &Plan.label?/1), do: usage()
    {parts, rest} = Enum.split_while(args, &(&1 != "--"))

    command =
      case rest do
        ["--", name | args] when name != "" -> [name | args]
        _ -> usage()
      end

    pin =
      case {mode, parts} do
        {"track", []} ->
          ""

        {"run", _} ->
          validate_parts!(parts)
          pin = System.get_env("AGENT_TALK_PIN", "")
          if pin == "", do: throw({:stop, 64, "Set AGENT_TALK_PIN to the reviewed prompt digest"})
          pin

        _ ->
          usage()
      end

    url = hub!()
    input = if mode == "track", do: :inherit, else: read_task()
    request = %{labels: labels, parts: parts, pin: pin}
    response = post(url, "start", request)
    id = response["id"]
    prompt = response["prompt"]

    unless attempt_id?(id) and is_binary(prompt),
      do: throw({:stop, 1, "Invalid start response"})

    IO.puts(:stderr, "attempt #{id}")
    if pin != "" and Prompts.hash(prompt) != pin, do: throw({:stop, 65, "Prompt digest mismatch"})

    stdin = if input == :inherit, do: input, else: [prompt, "\n# Task\n\n", input]
    {code, metrics} = Runner.run(command, stdin, pi)
    finish(url, id, code, metrics)
  end

  defp execute(_, _), do: usage()

  defp read_task do
    if :io.getopts()[:stdin] == true, do: usage()
    :ok = :io.setopts(encoding: :latin1)
    text = IO.binread(:stdio, :eof)
    unless is_binary(text) and String.valid?(text) and String.trim(text) != "", do: usage()
    if String.ends_with?(text, "\n"), do: text, else: text <> "\n"
  end

  defp finish(url, id, code, metrics) do
    result = %{id: id, code: code}
    post(url, "finish", if(metrics, do: Map.put(result, :pi, metrics), else: result))
    code
  catch
    {:stop, _, _} ->
      IO.puts(
        :stderr,
        "Missing completion for #{id} (exit #{code}). Check the result before retrying."
      )

      code
  end

  defp post({url, token}, path, data) do
    headers = [{~c"authorization", ~c"Bearer #{token}"}]
    request = {String.to_charlist(url <> path), headers, ~c"application/json", JSON.encode!(data)}
    opts = [timeout: 5000, autoredirect: false, autoretry: 0]

    with {:ok, {{_, 200, _}, _, body}} <-
           :httpc.request(:post, request, opts, body_format: :binary),
         {:ok, response} when is_map(response) <- JSON.decode(body) do
      response
    else
      _ -> throw({:stop, 1, "Hub request failed: #{path}"})
    end
  catch
    :exit, _ -> throw({:stop, 1, "Hub request failed: #{path}"})
  end

  defp usage do
    throw(
      {:stop, 64,
       """
       agent-talk [--pi-json] track PROJECT PROFILE TASK -- COMMAND [ARG...]
       agent-talk show ATTEMPT
       agent-talk assess ATTEMPT verified|failed
       agent-talk compose [--text] ACTIVITY|@PROFILE [PART...]
       agent-talk [--pi-json] run PROJECT PROFILE TASK ACTIVITY|@PROFILE [PART...] -- COMMAND [ARG...] < task.md
       """}
    )
  end
end
