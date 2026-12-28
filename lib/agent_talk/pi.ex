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
    tmp = physical_path(System.tmp_dir!())
    tree = physical_path(root)

    if List.starts_with?(Path.split(tmp), Path.split(tree)),
      do: raise("Temporary storage inside worktree")

    dir =
      Path.join(
        tmp,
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

  defp physical_path(path) do
    {resolved, 0} =
      System.cmd("/usr/bin/perl", [
        "-MCwd=abs_path",
        "-e",
        "print abs_path(shift) or die",
        "--",
        path
      ])

    true = Path.type(resolved) == :absolute
    resolved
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
        env: [{~c"TMPDIR", String.to_charlist(dir)}],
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
      streamed: %{},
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
  defp event("agent_start", _, _, %{phase: :ready} = s), do: %{s | phase: :first}
  defp event("turn_start", _, _, %{phase: :first} = s), do: %{s | phase: :input}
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

  defp event(type, %{"message" => m}, _, %{phase: phase} = s)
       when type in ~w(message_start message_end) and
              phase in [:input, :declaring, :declared, :user],
       do: input_event(type, m, s)

  defp event(
         "message_end",
         %{
           "message" =>
             %{
               "role" => "toolResult",
               "toolCallId" => id,
               "toolName" => name,
               "content" => content,
               "isError" => error
             } = result
         },
         _,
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

  defp event(type, %{"toolName" => name, "toolCallId" => id} = event, line, s)
       when type in ~w(tool_execution_start tool_execution_update tool_execution_end) and
              is_binary(name) and is_binary(id) do
    next = execution(event, s.tools[id])

    %{
      s
      | invalid: s.invalid or next == :invalid,
        tools: Map.put(s.tools, id, next),
        trace: [[line, "\n"] | s.trace],
        calls: s.calls + if(type == "tool_execution_start", do: 1, else: 0)
    }
  end

  defp event(
         "turn_end",
         %{"message" => message, "toolResults" => results},
         _,
         %{messages: [message | _], phase: phase} = s
       )
       when phase in [:answer, :intermediate] and is_list(results) do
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

  defp event("message_start", %{"message" => %{"role" => "assistant"}}, _, %{phase: :turn} = s),
    do: s

  defp event(
         "message_start",
         %{"message" => %{"role" => "toolResult"}},
         _,
         %{phase: :intermediate} = s
       ),
       do: s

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
