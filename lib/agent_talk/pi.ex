defmodule AgentTalk.Pi do
  @moduledoc "One ephemeral Pi process. Only completed assistant messages contribute usage."
  @flags ~w(-p --mode json --no-session --no-skills --no-context-files --no-extensions --no-mcp --no-prompt-templates)
  @read "read,grep,find,ls"
  def run(root, task, input) do
    start = now()
    result = launch(root, task, input, start + task["timeout_seconds"] * 1000)
    Map.put(result, :ms, now() - start)
  end

  defp now, do: System.monotonic_time(:millisecond)

  defp launch(root, task, input, deadline) do
    exe = System.find_executable("pi") || raise "pi not found on PATH"
    tools = if task["write_paths"] == [], do: @read, else: @read <> ",edit,write,bash"
    # Pi trims piped stdin. Pass one literal positional message, not @file syntax.
    args =
      @flags ++
        [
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
      buffer: "",
      invalid: false,
      output: nil,
      usage: [],
      assistants: [],
      trace: [],
      pending: %{},
      expected: %{},
      calls: 0
    })
  rescue
    error -> %{status: "failed to execute", verdict: "ERR", reason: Exception.message(error)}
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

    expected =
      for %{"type" => "toolCall", "id" => id, "name" => name} <- parts, into: %{}, do: {id, name}

    %{
      s
      | phase: phase,
        output: text,
        assistants: [m | s.assistants],
        expected: expected,
        usage: [m["usage"] | s.usage],
        invalid: s.invalid or phase == :invalid or not usage?(m["usage"])
    }
  end

  defp event("message_end", %{"message" => %{"role" => role}}, _, s)
       when role in ["user", "toolResult", "custom", "compactionSummary", "branchSummary"], do: s

  defp event(type, %{"toolName" => name, "toolCallId" => id}, line, s)
       when type in ~w(tool_execution_start tool_execution_update tool_execution_end) and
              is_binary(name) and is_binary(id) do
    start = type == "tool_execution_start"
    valid = if start, do: s.expected[id] == name, else: s.pending[id] == name

    pending =
      if type == "tool_execution_end",
        do: Map.delete(s.pending, id),
        else: Map.put(s.pending, id, name)

    %{
      s
      | invalid: s.invalid or not valid,
        pending: pending,
        expected: Map.delete(s.expected, id),
        trace: [[line, "\n"] | s.trace],
        calls: s.calls + if(start, do: 1, else: 0)
    }
  end

  defp event(
         "turn_end",
         %{"message" => message, "toolResults" => results},
         _,
         %{assistants: [message | _], phase: phase} = s
       )
       when phase in [:answer, :intermediate] and is_list(results) do
    complete = s.pending == %{} and s.expected == %{}

    %{
      s
      | phase: if(phase == :answer, do: :final, else: :active),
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
    assistants = Enum.filter(messages, &match?(%{"role" => "assistant"}, &1))

    %{
      s
      | phase: :ended,
        invalid:
          s.invalid or Enum.reverse(assistants) != s.assistants or
            List.last(messages) != hd(s.assistants)
    }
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

        s.invalid or overflow or s.pending != %{} or s.buffer != "" or s.phase != :done ->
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
