defmodule AgentTalk.Harness.Pi.Protocol do
  @moduledoc "Validate a single Pi JSON stream, independent of OS processes and chunk boundaries."

  def new(input) do
    %{
      phase: :new,
      input: input,
      buffer: "",
      invalid: false,
      output: nil,
      usage: [],
      messages: [],
      results: [],
      trace: [],
      streamed: %{},
      tools: %{},
      calls: 0
    }
  end

  def push(chunk, state), do: lines(state.buffer <> chunk, state)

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
  defp event("agent_start", _, _, %{phase: :ready} = s), do: %{s | phase: :first}
  defp event("turn_start", _, _, %{phase: :first} = s), do: %{s | phase: :input}
  defp event("turn_start", _, _, %{phase: :active} = s), do: %{s | phase: :turn}

  defp event(type, %{"message" => m}, _, s) when type in ~w(message_start message_end),
    do: message(type, m, s)

  defp event(type, %{"toolName" => name, "toolCallId" => id} = event, line, s)
       when type in ~w(tool_execution_start tool_execution_update tool_execution_end) and
              is_binary(name) and is_binary(id) do
    record_execution(type, id, event, line, s)
  end

  defp event(
         "turn_end",
         %{"message" => message, "toolResults" => results},
         _,
         %{messages: [message | _], phase: phase} = s
       )
       when phase in [:answer, :intermediate] and is_list(results) do
    complete_turn(message, results, s)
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

  defp event("queue_update", %{"steering" => [], "followUp" => []}, _, s), do: s
  defp event("thinking_level_changed", %{"level" => level}, _, s) when is_binary(level), do: s

  defp event(
         "message_update",
         %{
           "usage" => usage,
           "assistantMessageEvent" => %{"type" => type, "contentIndex" => i} = update
         },
         _,
         %{phase: :turn} = s
       )
       when is_integer(i) and i >= 0 and is_map(usage) do
    update(type, update, i, %{s | invalid: s.invalid or not usage?(usage)})
  end

  defp event(_, _, _, s), do: %{s | invalid: true}

  defp message(type, m, %{phase: phase} = s) when phase in [:input, :declaring, :declared, :user],
    do: input_event(type, m, s)

  defp message("message_start", %{"role" => "assistant"}, %{phase: :turn} = s), do: s
  defp message("message_start", %{"role" => "toolResult"}, %{phase: :intermediate} = s), do: s

  defp message(
         "message_end",
         %{"role" => "assistant", "content" => parts} = m,
         %{phase: :turn} = s
       )
       when is_list(parts) do
    text = for %{"type" => "text", "text" => t} when is_binary(t) <- parts, into: "", do: t

    phase = turn(m["stopReason"], parts)

    tools = expected_tools(parts)

    %{
      s
      | phase: phase,
        output: if(m["stopReason"] != "toolUse", do: text),
        messages: [m | s.messages],
        tools: tools,
        streamed: %{},
        usage: [m["usage"] | s.usage],
        invalid:
          s.invalid or phase == :invalid or not usage?(m["usage"]) or
            not calls_match?(parts, tools, s.streamed)
    }
  end

  defp message(
         "message_end",
         %{
           "role" => "toolResult",
           "toolCallId" => id,
           "toolName" => name,
           "content" => content,
           "isError" => error
         } = result,
         s
       ) do
    valid = s.tools[id] === {name, :ended, content, error}

    %{
      s
      | tools: Map.delete(s.tools, id),
        results: [result | s.results],
        invalid: s.invalid or not valid
    }
  end

  defp message(_, _, s), do: %{s | invalid: true}

  defp record_execution(type, id, event, line, s) do
    next = execution(event, s.tools[id])

    %{
      s
      | invalid: s.invalid or next == :invalid,
        tools: Map.put(s.tools, id, next),
        trace: [[line, "\n"] | s.trace],
        calls: s.calls + if(type == "tool_execution_start", do: 1, else: 0)
    }
  end

  defp complete_turn(message, results, %{phase: phase} = s) do
    # Executions can finish in any order, but result messages follow the assistant's calls.
    call_ids = for %{"type" => "toolCall", "id" => id} <- message["content"], do: id

    complete =
      s.tools == %{} and Enum.reverse(s.results) == results and
        Enum.map(results, & &1["toolCallId"]) == call_ids

    %{
      s
      | phase: if(phase == :answer, do: :final, else: :active),
        results: [],
        messages: s.results ++ s.messages,
        invalid: s.invalid or not complete
    }
  end

  defp input_event("message_start", %{"role" => "system"} = m, %{phase: :input} = s),
    do: %{s | phase: :declaring, messages: [m], invalid: s.invalid or not declaration?(m)}

  defp input_event("message_end", m, %{phase: :declaring, messages: [m]} = s),
    do: %{s | phase: :declared}

  defp input_event("message_start", %{"role" => "user"} = m, %{phase: phase} = s)
       when phase in [:input, :declared],
       do: %{s | phase: :user, invalid: s.invalid or not user_input?(m, s.input)}

  defp input_event("message_end", %{"role" => "user"} = m, %{phase: phase} = s)
       when phase in [:input, :declared, :user],
       do: %{
         s
         | phase: :turn,
           messages: [m | s.messages],
           invalid: s.invalid or not user_input?(m, s.input)
       }

  defp input_event(_, _, s), do: %{s | invalid: true}

  defp user_input?(%{"content" => [%{"type" => "text", "text" => text}]}, text), do: true
  defp user_input?(_, _), do: false

  # A fresh loop may announce available tools before delivering the literal input.
  defp declaration?(%{"sections" => sections} = m) when is_map(sections) do
    Enum.all?(sections, fn {_name, text} -> is_binary(text) end) and
      declaration?(Map.delete(m, "sections"))
  end

  defp declaration?(%{"content" => "", "timestamp" => ts, "toolsAdded" => [_ | _] = tools} = m)
       when is_integer(ts) and map_size(m) == 4, do: Enum.all?(tools, &tool_definition?/1)

  defp declaration?(_), do: false

  defp tool_definition?(%{"name" => name, "description" => description, "parameters" => params}),
    do: is_binary(name) and is_binary(description) and is_map(params)

  defp tool_definition?(_), do: false

  defp update("toolcall_end", %{"toolCall" => call}, i, s) do
    valid = tool_call?(call) and not Map.has_key?(s.streamed, i)
    %{s | invalid: s.invalid or not valid, streamed: Map.put(s.streamed, i, call)}
  end

  defp update(type, update, _, s) do
    valid =
      case type do
        t when t in ~w(text_start thinking_start) -> true
        t when t in ~w(text_delta thinking_delta toolcall_delta) -> is_binary(update["delta"])
        t when t in ~w(text_end thinking_end) -> is_binary(update["content"])
        "toolcall_start" -> is_binary(update["id"]) and is_binary(update["toolName"])
        _ -> false
      end

    %{s | invalid: s.invalid or not valid}
  end

  defp tool_call?(%{"type" => "toolCall", "id" => id, "name" => name, "arguments" => args}),
    do: is_binary(id) and is_binary(name) and is_map(args)

  defp tool_call?(_), do: false

  defp expected_tools(parts) do
    for %{"type" => "toolCall", "id" => id, "name" => name, "arguments" => args} <- parts,
        into: %{},
        do: {id, {name, :expected, args}}
  end

  # Updates may be sparse. Only completed calls bind a final content index.
  defp calls_match?(parts, tools, streamed) do
    indexed = parts |> Enum.with_index() |> Map.new(fn {part, i} -> {i, part} end)

    map_size(tools) == Enum.count(parts, &tool_call?/1) and
      Enum.all?(streamed, fn {i, call} -> indexed[i] === call end)
  end

  defp execution(
         %{"type" => "tool_execution_start", "toolName" => name, "args" => args},
         {name, :expected, args}
       ),
       do: {name, :started, args}

  defp execution(
         %{
           "type" => "tool_execution_update",
           "toolName" => name,
           "args" => args,
           "partialResult" => partial
         },
         {name, :started, args} = state
       )
       when is_map(args) and is_map(partial), do: state

  defp execution(
         %{
           "type" => "tool_execution_end",
           "toolName" => name,
           "result" => %{"content" => content},
           "isError" => error
         },
         {name, :started, _args}
       )
       when is_list(content) and is_boolean(error), do: {name, :ended, content, error}

  defp execution(_, _), do: :invalid

  defp turn("stop", parts),
    do: if(Enum.all?(parts, &answer_block?/1), do: :answer, else: :invalid)

  defp turn("toolUse", parts) do
    {tools, other} = Enum.split_with(parts, &tool_call?/1)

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

  def finish(s, {:exit, code}), do: finish_result(s, code)
  def finish(s, :timeout), do: finish_result(s, nil)

  def finish(s, {:error, reason}),
    do: %{finish_result(s, nil) | status: "failed to execute", reason: reason}

  defp finish_result(s, code) do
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

    # Pi flags billed totals explicitly. Missing or false means a catalog estimate.
    cost =
      if Enum.all?(s.usage, &match?(%{"cost" => %{"totalFromProvider" => true}}, &1)),
        do: total(s.usage, ["cost", "total"])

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
