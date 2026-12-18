defmodule AgentTalk.Diagnostics do
  @moduledoc "Bounded stderr counters and hints. Never retain text in the result."
  @signals [
    {"authentication_failed",
     ~r/unauthorized|authentication failed|invalid api key|invalid_api_key/i},
    {"rate_limited", ~r/rate limit|too many requests|rate_limit/i},
    {"model_not_found", ~r/model not found|unknown model|model_not_found/i},
    {"connection_failed", ~r/connection refused|econnrefused|enotfound/i},
    {"timeout", ~r/timed out|timeout/i},
    {"permission_denied", ~r/permission denied|eacces/i},
    {"invalid_configuration", ~r/unknown option|invalid configuration/i},
    {"out_of_memory", ~r/out of memory|heap limit/i},
    {"context_limit", ~r/context length|context window/i}
  ]

  @any_signal Regex.compile!(
                Enum.map_join(@signals, "|", fn {_, re} -> Regex.source(re) end),
                "i"
              )

  def read(chunks) do
    start = System.monotonic_time(:millisecond)
    initial = %{bytes: 0, lines: 0, categories: [], first_event_ms: nil, last_event_ms: nil}

    {result, tail} =
      Enum.reduce(chunks, {initial, ""}, fn bytes, {acc, tail} ->
        now = System.monotonic_time(:millisecond) - start
        data = tail <> bytes

        categories =
          if Regex.match?(@any_signal, data) do
            for {label, pattern} <- @signals,
                label in acc.categories or Regex.match?(pattern, data),
                do: label
          else
            acc.categories
          end

        lines = length(:binary.matches(bytes, "\n"))
        keep = min(32, byte_size(data))

        {%{
           acc
           | bytes: acc.bytes + byte_size(bytes),
             lines: acc.lines + lines,
             first_event_ms: acc.first_event_ms || now,
             last_event_ms: now,
             categories: categories
         }, binary_part(data, byte_size(data) - keep, keep)}
      end)

    partial = tail != "" and not String.ends_with?(tail, "\n")
    result |> Map.update!(:lines, &(&1 + if(partial, do: 1, else: 0))) |> Map.put(:complete, true)
  end
end
