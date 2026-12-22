defmodule AgentTalk.Pi do
  @moduledoc "Bounded Pi JSONL accounting. Keep final answer text separate from metrics."
  @limit 1_048_576
  @tokens ~w(input output cacheRead cacheWrite)
  @counts ~w(messages tools errors discarded)
  @identity ~w(provider model)

  def read(chunks, profile \\ nil) do
    totals =
      Map.new(@tokens ++ @counts, &{&1, 0})
      |> Map.merge(%{"provider" => nil, "model" => nil, "cost" => 0, "complete" => false})

    totals =
      if profile do
        Map.merge(totals, %{
          "start_ns" => System.system_time(:nanosecond),
          profile: profile,
          activity: []
        })
      else
        totals
      end

    {tail, {metrics, answer}} = Enum.reduce(chunks, {"", {totals, ""}}, &consume/2)
    {metrics, answer} = if tail == "", do: {metrics, answer}, else: discard({metrics, answer})
    {last, metrics} = Map.pop(metrics, :last)
    complete = metrics["complete"] and metrics["discarded"] == 0 and not is_nil(last)

    metrics =
      if metrics["messages"] == 0,
        do: Map.merge(metrics, Map.new(["cost" | @tokens], &{&1, nil})),
        else: metrics

    {summary(Map.put(metrics, "complete", complete), profile), answer}
  end

  defp summary(metrics, nil), do: metrics

  defp summary(metrics, pi) do
    entries = Enum.reverse(metrics.activity) |> Enum.map(&Map.delete(&1, :key))
    metrics = Map.drop(metrics, [:profile, :activity])

    metrics =
      Enum.reduce(@identity, metrics, fn key, m ->
        if m[key] == pi[key], do: m, else: Map.put(m, key, nil)
      end)

    Map.merge(metrics, %{
      "activity" => entries,
      "end_ns" => System.system_time(:nanosecond),
      "version" => pi["version"],
      "complete" => metrics["complete"] and Enum.all?(entries, & &1["end_ns"])
    })
  end

  defp consume(chunk, {tail, state}) do
    case :binary.split(chunk, "\n") do
      [part] -> {append(tail, part), state}
      [part, rest] -> consume(rest, {"", record(append(tail, part), state)})
    end
  end

  defp append(:skip, _), do: :skip
  defp append(tail, part) when byte_size(tail) + byte_size(part) > @limit, do: :skip
  defp append(tail, part), do: tail <> part

  defp record(:skip, state), do: discard(state)

  defp record(line, state) do
    case JSON.decode(line) do
      {:ok, %{"type" => type} = event} when is_binary(type) -> event(event, observe(event, state))
      _ -> discard(state)
    end
  rescue
    _ -> discard(state)
  end

  defp observe(%{"type" => type} = event, {%{activity: entries} = m, a})
       when type in ~w(turn_start tool_execution_start tool_execution_end turn_end) do
    tool = String.starts_with?(type, "tool")

    key =
      if tool, do: :crypto.hash(:sha256, :erlang.term_to_binary(event["toolCallId"])), else: :turn

    now = System.system_time(:nanosecond)

    cond do
      String.ends_with?(type, "_end") ->
        finish_activity({m, a}, key, %{"end_ns" => now, "error" => event["isError"] == true})

      length(entries) >= 256 ->
        discard({m, a})

      true ->
        name =
          if tool and event["toolName"] in m.profile["tools"], do: :binary.copy(event["toolName"])

        entry = %{
          "kind" => if(tool, do: "tool", else: "turn"),
          "start_ns" => now,
          "name" => name,
          key: key
        }

        {%{m | activity: [entry | entries]}, a}
    end
  end

  defp observe(_, state), do: state

  defp finish_activity({m, answer} = state, key, result) do
    case Enum.find_index(m.activity, &(&1.key == key and is_nil(&1["end_ns"]))) do
      nil ->
        discard(state)

      index ->
        entries = List.update_at(m.activity, index, &Map.merge(&1, result))
        {%{m | activity: entries}, answer}
    end
  end

  defp discard({m, _}), do: {increment(m, "discarded"), ""}
  defp increment(m, key), do: Map.update!(m, key, &(&1 + 1))

  defp event(%{"type" => "agent_settled"}, {m, a}), do: {Map.put(m, "complete", true), a}

  defp event(%{"type" => type}, state) when type in ["agent_start", "turn_start"],
    do: start_turn(state)

  defp event(%{"type" => "message_start", "message" => %{"role" => "assistant"}}, state),
    do: start_turn(state)

  defp event(%{"type" => "tool_execution_start"}, {m, a}), do: {increment(m, "tools"), a}

  defp event(%{"type" => "tool_execution_end", "isError" => true}, {m, a}),
    do: {increment(m, "errors"), a}

  defp event(
         %{"type" => "message_end", "message" => %{"role" => "assistant"} = msg},
         {m, _} = state
       ) do
    # Keep one fingerprint per turn. Identical replies on later turns count separately.
    key = :crypto.hash(:sha256, :erlang.term_to_binary(msg, [:deterministic]))
    if m[:last] == key, do: state, else: assistant(msg, Map.put(m, :last, key))
  end

  defp event(_, state), do: state

  defp start_turn({m, _}), do: {Map.delete(%{m | "complete" => false}, :last), ""}

  defp assistant(msg, m) do
    usage =
      case msg["usage"] do
        u when is_map(u) -> u
        _ -> %{}
      end

    m = Enum.reduce(@tokens, m, fn k, acc -> Map.update!(acc, k, &add(&1, usage[k], true)) end)

    cost =
      case usage["cost"] do
        %{"total" => n} -> n
        _ -> nil
      end

    m = Map.update!(m, "cost", &add(&1, cost, false))
    m = Enum.reduce(@identity, m, fn k, acc -> Map.put(acc, k, identity(acc[k], msg[k])) end)
    m = if msg["stopReason"] in ["error", "aborted"], do: increment(m, "errors"), else: m

    answer =
      case {msg["stopReason"], msg["content"]} do
        {reason, blocks} when reason in [nil, "stop"] and is_list(blocks) ->
          for %{"type" => "text", "text" => text} <- blocks, is_binary(text), into: "", do: text

        _ ->
          ""
      end

    {increment(%{m | "complete" => false}, "messages"), answer}
  end

  defp add(total, value, integer)
       when is_number(total) and is_number(value) and value >= 0 and value <= 1.0e15 and
              (not integer or is_integer(value)),
       do: total + value

  defp add(_, _, _), do: nil

  defp identity(previous, value) do
    cond do
      not identifier?(value) -> nil
      previous in [nil, value] -> :binary.copy(value)
      true -> "mixed"
    end
  end

  defp identifier?(v),
    do: is_binary(v) and byte_size(v) in 1..120 and Regex.match?(~r/\A[a-zA-Z0-9._:+-]+\z/, v)

  def valid?(m) when is_map(m) and map_size(m) == 12 do
    is_boolean(m["complete"]) and
      Enum.all?(@identity, fn k -> Map.has_key?(m, k) and (is_nil(m[k]) or identifier?(m[k])) end) and
      Enum.all?(@counts, fn k -> is_integer(m[k]) and m[k] >= 0 end) and
      Enum.all?(@tokens, fn k ->
        Map.has_key?(m, k) and (is_nil(m[k]) or (is_integer(m[k]) and m[k] >= 0))
      end) and
      Map.has_key?(m, "cost") and (is_nil(m["cost"]) or (is_number(m["cost"]) and m["cost"] >= 0))
  end

  def valid?(_), do: false
end
