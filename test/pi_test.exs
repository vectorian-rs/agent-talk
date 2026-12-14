defmodule AgentTalk.PiTest do
  use ExUnit.Case, async: true
  alias AgentTalk.Pi

  test "count final assistant usage once, across turns and retries, not deltas or summaries" do
    usage = %{input: 4, output: 2, cacheRead: 3, cacheWrite: 5, cost: %{total: 0.125}}

    msg = %{
      role: "assistant",
      model: "local-test",
      provider: "local",
      usage: usage,
      content: [%{type: "thinking", thinking: "private"}, %{type: "text", text: "ok ✓"}]
    }

    events = [
      %{type: "session"},
      %{type: "message_update", usage: usage},
      %{type: "message_end", message: %{msg | content: []}},
      %{type: "tool_execution_start"},
      %{type: "tool_execution_end", isError: true},
      %{type: "agent_end", messages: [msg]},
      %{type: "agent_start"},
      %{type: "message_end", message: msg},
      %{type: "agent_settled"}
    ]

    input = Enum.map_join(events, &(JSON.encode!(&1) <> "\r\n"))
    chunks = for <<byte <- input>>, do: <<byte>>
    assert {metrics, "ok ✓"} = Pi.read(chunks)
    assert Pi.valid?(metrics)

    assert %{
             "complete" => true,
             "input" => 8,
             "output" => 4,
             "cacheRead" => 6,
             "cacheWrite" => 10,
             "cost" => 0.25,
             "tools" => 1,
             "errors" => 1,
             "messages" => 2
           } = metrics

    refute Pi.valid?(Map.put(metrics, "payload", "private"))
    refute Pi.valid?(Map.put(metrics, "model", "/private/path"))
  end

  test "skip oversized and malformed records, recover and flag truncated streams" do
    big = Stream.duplicate(:binary.copy("x", 16384), 6400)

    rest = [
      "\nnot json\n",
      ~S({"type":"message_end","message":{"role":"assistant","content":[{"type":"text","text":"next"}]}}),
      "\n",
      ~S({"type":"agent_settled"}),
      "\npartial"
    ]

    assert {metrics, ""} = Pi.read(Stream.concat(big, rest))
    assert {_, "next"} = Pi.read(Stream.concat(big, Enum.drop(rest, -1) ++ ["\n"]))
    assert %{"complete" => false, "discarded" => 3, "cost" => nil, "input" => nil} = metrics
    assert Pi.valid?(metrics)
  end
end
