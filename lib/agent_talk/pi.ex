defmodule AgentTalk.Pi do
  @moduledoc "One ephemeral Pi process. Only completed assistant messages contribute usage."
  @flags ~w(-p --mode json --no-session --no-approve --no-skills --no-context-files --no-extensions --no-mcp --no-prompt-templates)
  @read "read,grep,find,ls"
  def run(root, task, input) do
    start = now()
    result = launch(root, task, input, start + task["timeout_seconds"] * 1000)
    Map.put(result, :ms, now() - start)
  end

  defp now, do: System.monotonic_time(:millisecond)

  defp launch(root, task, input, deadline) do
    exe = System.find_executable("pi") || raise "pi not found on PATH"
    # No project or global settings may re-enable retries or add context.
    dir =
      Path.join(
        System.tmp_dir!(),
        "agent-talk-" <> Base.url_encode64(:crypto.strong_rand_bytes(18))
      )

    File.mkdir!(dir)

    try do
      File.chmod!(dir, 0o700)

      settings = %{
        retry: %{enabled: false, maxRetries: 0, provider: %{maxRetries: 0}},
        compaction: %{enabled: false}
      }

      # Retain provider resolution and Pi's credential store without copying secrets.
      source = Path.expand(System.get_env("PI_CODING_AGENT_DIR", "~/.pi/agent"))

      for name <- ~w(auth.json models.json),
          file = Path.join(source, name),
          File.regular?(file),
          do: File.ln_s!(file, Path.join(dir, name))

      File.write!(Path.join(dir, "settings.json"), JSON.encode!(settings))
      invoke(exe, root, task, input, deadline, dir)
    after
      File.rm_rf!(dir)
    end
  rescue
    error -> %{status: "failed to execute", verdict: "ERR", reason: Exception.message(error)}
  end

  defp invoke(exe, root, task, input, deadline, dir) do
    tools = if task["write_paths"] == [], do: @read, else: @read <> ",edit,write,bash"
    # Pi trims piped stdin. Pass one literal positional message, not @file syntax.
    args =
      @flags ++
        [
          "--agent-dir",
          dir,
          "--system-prompt",
          "/dev/null",
          "--append-system-prompt",
          "/dev/null",
          "--tools",
          tools,
          "--model",
          task["model"],
          "--thinking",
          task["effort"],
          input
        ]

    # A read-only port inherits server stdin; a two-way port cannot half-close it.
    # Redirect before exec, preserving the port PID and literal argv (no shell).
    redirect = ~S|open STDIN, "<", "/dev/null" or die; exec {$ARGV[0]} @ARGV or die|

    port =
      Port.open({:spawn_executable, "/usr/bin/perl"}, [
        :binary,
        :exit_status,
        cd: root,
        args: ["-e", redirect, "--", exe | args]
      ])

    collect(port, deadline, %{
      phase: :new,
      input: input,
      buffer: "",
      invalid: false,
      output: nil,
      usage: [],
      messages: [],
      results: [],
      trace: [],
      tools: %{},
      calls: 0
    })
  end

  defp collect(port, deadline, state) do
    remaining = deadline - now()

    if remaining <= 0 do
      AgentTalk.Command.stop(port)
      finish(state, nil)
    else
      receive do
        {^port, {:data, chunk}} -> collect(port, deadline, lines(state.buffer <> chunk, state))
        {^port, {:exit_status, code}} -> finish(state, code)
      after
        min(remaining, 4_294_967_295) -> collect(port, deadline, state)
      end
    end
  end

  defp lines(bytes, state) do
    case :binary.split(bytes, "\n") do
      [rest] -> %{state | buffer: rest}
      [line, rest] -> lines(rest, parse(line, state))
    end
  end

  defp parse(line, state) do
    case JSON.decode(line) do
      {:ok, %{"type" => type} = event} when is_binary(type) -> event(type, event, line, state)
      _ -> %{state | invalid: true}
    end
  end

  defp event("session", %{"id" => id}, _, %{phase: :new} = s) when is_binary(id),
    do: %{s | phase: :ready}

  defp event(_, _, _, %{phase: phase} = s) when phase in [:new, :done], do: %{s | invalid: true}
  defp event("agent_start", _, _, %{phase: :ready} = s), do: %{s | phase: :active}
  defp event("turn_start", _, _, %{phase: :active} = s), do: %{s | phase: :turn}

  defp event(
         "message_end",
         %{"message" => %{"role" => "assistant", "content" => parts} = m},
         _,
         %{phase: :turn} = s
       )
       when is_list(parts) do
    text = for %{"type" => "text", "text" => t} when is_binary(t) <- parts, into: "", do: t

    phase = turn(m["stopReason"], parts)

    calls =
      for %{"type" => "toolCall", "id" => id, "name" => name} <- parts,
          do: {id, {name, :expected}}

    tools = Map.new(calls)

    %{
      s
      | phase: phase,
        output: if(m["stopReason"] != "toolUse", do: text),
        messages: [m | s.messages],
        tools: tools,
        usage: [m["usage"] | s.usage],
        invalid:
          s.invalid or s.messages == [] or phase == :invalid or map_size(tools) != length(calls) or
            not usage?(m["usage"])
    }
  end

  defp event(
         "message_end",
         %{
           "message" =>
             %{"role" => "user", "content" => [%{"type" => "text", "text" => text}]} = m
         },
         _,
         %{phase: :turn, messages: [], input: text} = s
       ),
       do: %{s | messages: [m]}

  defp event(
         "message_end",
         %{
           "message" => %{"role" => "toolResult", "toolCallId" => id, "toolName" => name} = result
         },
         _,
         s
       ) do
    valid = s.tools[id] == {name, :ended}

    %{
      s
      | tools: Map.delete(s.tools, id),
        results: [result | s.results],
        invalid: s.invalid or not valid
    }
  end

  defp event(type, %{"toolName" => name, "toolCallId" => id}, line, s)
       when type in ~w(tool_execution_start tool_execution_update tool_execution_end) and
              is_binary(name) and is_binary(id) do
    {before, next} =
      case type do
        "tool_execution_start" -> {:expected, :started}
        "tool_execution_update" -> {:started, :started}
        "tool_execution_end" -> {:started, :ended}
      end

    %{
      s
      | invalid: s.invalid or s.tools[id] != {name, before},
        tools: Map.put(s.tools, id, {name, next}),
        trace: [[line, "\n"] | s.trace],
        calls: s.calls + if(before == :expected, do: 1, else: 0)
    }
  end

  defp event(
         "turn_end",
         %{"message" => message, "toolResults" => results},
         _,
         %{messages: [message | _], phase: phase} = s
       )
       when phase in [:answer, :intermediate] and is_list(results) do
    complete = s.tools == %{} and Enum.reverse(s.results) == results

    %{
      s
      | phase: if(phase == :answer, do: :final, else: :active),
        results: [],
        messages: s.results ++ s.messages,
        invalid: s.invalid or not complete
    }
  end

  defp event(
         "agent_end",
         %{"messages" => messages, "willRetry" => false},
         _,
         %{phase: :final} = s
       )
       when is_list(messages) do
    %{s | phase: :ended, invalid: s.invalid or Enum.reverse(s.messages) != messages}
  end

  defp event("agent_settled", %{"aborted" => false}, _, %{phase: :ended} = s),
    do: %{s | phase: :done}

  defp event(type, _, _, s)
       when type in ~w(message_start message_update queue_update thinking_level_changed),
       do: s

  defp event(_, _, _, s), do: %{s | invalid: true}

  defp turn("stop", parts),
    do: if(Enum.all?(parts, &answer_block?/1), do: :answer, else: :invalid)

  defp turn("toolUse", parts) do
    {tools, other} =
      Enum.split_with(
        parts,
        &match?(
          %{"type" => "toolCall", "id" => id, "name" => name, "arguments" => args}
          when is_binary(id) and is_binary(name) and is_map(args),
          &1
        )
      )

    if tools != [] and Enum.all?(other, &answer_block?/1), do: :intermediate, else: :invalid
  end

  defp turn(_, _), do: :invalid

  defp answer_block?(%{"type" => "text", "text" => text}), do: is_binary(text)
  defp answer_block?(%{"type" => "thinking"}), do: true
  defp answer_block?(_), do: false

  defp usage?(nil), do: true

  defp usage?(u) when is_map(u) do
    Enum.all?([u["input"], u["output"]], fn n ->
      is_nil(n) or (is_integer(n) and n in 0..9_223_372_036_854_775_807)
    end)
  end

  defp usage?(_), do: false

  defp finish(s, code) do
    input = total(s.usage, ["input"])
    output = total(s.usage, ["output"])
    overflow = Enum.any?([input, output], &(is_number(&1) and &1 > 9_223_372_036_854_775_807))

    reason =
      cond do
        is_nil(code) ->
          "Task timed out"

        code != 0 ->
          "Pi exited with status #{code}"

        s.invalid or overflow or s.tools != %{} or s.buffer != "" or s.phase != :done ->
          "Invalid or incomplete Pi stream"

        not Regex.match?(~r/\A(?:OK|ERR)(?:[ \t]+|:[ \t]*|\r?\n)\S/u, s.output) ->
          "Missing verdict or summary"

        String.starts_with?(s.output, "ERR") ->
          "Agent returned ERR"

        true ->
          nil
      end

    cost = total(s.usage, ["cost", "total"])

    %{
      status: if(code, do: "completed", else: "timed out"),
      code: code,
      reason: reason,
      verdict: if(reason, do: "ERR", else: "OK"),
      output: s.output,
      trace: IO.iodata_to_binary(Enum.reverse(s.trace)),
      tool_calls: if(s.phase != :new, do: s.calls),
      input_tokens: unless(overflow, do: input),
      output_tokens: unless(overflow, do: output),
      cost: cost,
      currency: if(cost, do: "USD")
    }
  end

  defp total([], _), do: nil

  defp total(usage, path) do
    values = Enum.map(usage, &get_in(&1, path))
    if Enum.all?(values, &(is_number(&1) and &1 >= 0)), do: Enum.sum(values)
  rescue
    _ -> nil
  end
end
