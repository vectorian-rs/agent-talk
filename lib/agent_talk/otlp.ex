defmodule AgentTalk.OTLP do
  @moduledoc "Best-effort OpenTelemetry traces to a loopback OTLP/HTTP JSON collector."

  # Separate from command workers. Drop on saturation, with no pending queue or retries.
  def supervisor, do: {Task.Supervisor, name: __MODULE__, max_children: 2}

  def export(nil, _, _), do: :ok

  def export(port, id, result) do
    now = System.system_time(:nanosecond)
    Task.Supervisor.start_child(__MODULE__, fn -> send_trace(port, spans(id, result, now)) end)
  catch
    :exit, _ -> :unavailable
  end

  defp send_trace(port, spans) do
    resource = %{attributes: attributes(%{"service.name" => "agent-talk"})}
    scope = %{scope: %{name: "agent-talk"}, spans: spans}
    body = JSON.encode!(%{resourceSpans: [%{resource: resource, scopeSpans: [scope]}]})
    url = ~c"http://127.0.0.1:#{port}/v1/traces"
    opts = [timeout: 1000, connect_timeout: 250, autoredirect: false, autoretry: 0]
    # httpc can replay a POST on a reused connection even with autoretry disabled.
    headers = [{~c"connection", ~c"close"}]
    :httpc.request(:post, {url, headers, ~c"application/json", body}, opts, [])
  end

  # The SQLite attempt ID is already a random 128-bit trace ID. Its first half
  # identifies the root even when an assessment arrives after a server restart.
  defp root(id), do: binary_part(id, 0, 16)

  defp spans(id, {:assessment, outcome}, now) do
    fields = %{"agent_talk.attempt.id" => id, "agent_talk.outcome" => outcome}

    event = %{
      name: "agent_talk.assessment",
      timeUnixNano: to_string(now),
      attributes: attributes(fields)
    }

    review = span(id, root(id), "agent_talk.assessment", now, now, %{}, nil)
    [Map.put(review, :events, [event])]
  end

  defp spans(id, {:attempt, [start, elapsed, stage, digest], stop, state, code, pi}, _) do
    error =
      cond do
        state != "finished" -> state
        code != 0 -> "nonzero_exit"
        true -> nil
      end

    fields = %{
      "agent_talk.attempt.id" => id,
      "agent_talk.stage" => stage,
      "agent_talk.prompt.digest" => if(digest != "-", do: digest),
      "agent_talk.duration_ms" => elapsed,
      "agent_talk.state" => state,
      "agent_talk.exit_code" => code,
      "agent_talk.complete" => pi["complete"]
    }

    attempt = span(id, nil, "agent_talk.attempt", start * 1_000_000, stop, fields, error)
    [attempt | agent(id, pi, error)]
  end

  defp agent(id, %{"activity" => activity} = pi, error) do
    # Pi reports uncached input separately. GenAI input includes both cache counts.
    counts = [pi["input"], pi["cacheRead"], pi["cacheWrite"]]
    cost = if is_number(pi["cost"]), do: :erlang.float(pi["cost"])

    fields = %{
      "gen_ai.operation.name" => "invoke_agent",
      "gen_ai.agent.name" => "pi",
      "gen_ai.agent.version" => pi["version"],
      "gen_ai.provider.name" => pi["provider"],
      "gen_ai.response.model" => pi["model"],
      "gen_ai.usage.input_tokens" => if(Enum.all?(counts, &is_integer/1), do: Enum.sum(counts)),
      "gen_ai.usage.output_tokens" => pi["output"],
      "gen_ai.usage.cache_read.input_tokens" => pi["cacheRead"],
      "gen_ai.usage.cache_creation.input_tokens" => pi["cacheWrite"],
      "agent_talk.cost" => cost,
      "agent_talk.currency" => cost && "USD"
    }

    agent = span(id, root(id), "invoke_agent pi", pi["start_ns"], pi["end_ns"], fields, error)

    operations = for %{"end_ns" => _} = op <- activity, do: operation(id, agent.spanId, op)
    [agent | operations]
  end

  defp agent(_, _, _), do: []

  defp operation(id, parent, %{"kind" => "turn"} = op) do
    span(id, parent, "agent_talk.turn", op["start_ns"], op["end_ns"], %{}, nil)
  end

  defp operation(id, parent, %{"kind" => "tool"} = op) do
    fields = %{"gen_ai.operation.name" => "execute_tool", "gen_ai.tool.name" => op["name"]}
    error = if op["error"], do: "tool_error"
    span(id, parent, "execute_tool", op["start_ns"], op["end_ns"], fields, error)
  end

  defp span(id, parent, name, start, stop, fields, error) do
    span = %{
      traceId: id,
      spanId:
        if(parent, do: Base.encode16(:crypto.strong_rand_bytes(8), case: :lower), else: root(id)),
      name: name,
      kind: 1,
      startTimeUnixNano: to_string(start),
      endTimeUnixNano: to_string(max(start, stop)),
      attributes: attributes(Map.put(fields, "error.type", error)),
      status: %{code: if(error, do: 2, else: 0)}
    }

    if parent, do: Map.put(span, :parentSpanId, parent), else: span
  end

  defp attributes(fields) do
    for {key, value} <- fields,
        not is_nil(value),
        not is_integer(value) or value <= 9_223_372_036_854_775_807,
        do: %{key: key, value: encode(value)}
  end

  defp encode(v) when is_binary(v), do: %{stringValue: v}
  defp encode(v) when is_boolean(v), do: %{boolValue: v}
  defp encode(v) when is_integer(v), do: %{intValue: to_string(v)}
  defp encode(v) when is_float(v), do: %{doubleValue: v}
end
