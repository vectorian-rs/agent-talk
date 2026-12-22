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

  test "count one assistant completion once and retain identical answers on later turns" do
    msg = %{role: "assistant", usage: %{input: 3, cost: %{total: 0.1}}}
    done = %{type: "message_end", message: msg}
    turn = %{type: "turn_start"}
    {metrics, _} = replay([done, done, turn, done, done])
    assert %{"complete" => true, "input" => 6, "messages" => 2, "cost" => 0.2} = metrics
  end

  test "a settled empty retry keeps earlier usage but has no answer" do
    msg = %{role: "assistant", content: [%{type: "text", text: "old"}], usage: %{input: 3}}
    done = %{type: "message_end", message: msg}
    retry = %{type: "agent_start"}
    assert {m, ""} = replay([done, retry])
    assert %{"complete" => false, "messages" => 1, "input" => 3} = m
    assert {%{"complete" => true, "messages" => 2}, "old"} = replay([done, retry, done])
  end

  defp replay(events) do
    ([%{type: "agent_start"} | events] ++ [%{type: "agent_settled"}])
    |> Enum.map(&(JSON.encode!(&1) <> "\n"))
    |> Pi.read()
  end

  test "cap activity independently of accounting and reject unapproved identities" do
    events = [
      %{type: "tool_execution_start", toolName: "read", toolCallId: "private"},
      %{type: "tool_execution_end", toolCallId: "private", isError: false}
    ]

    tools = Stream.duplicate(events, 300) |> Stream.flat_map(& &1)

    done = [
      %{type: "message_end", message: %{role: "assistant", model: "private"}},
      %{type: "agent_settled"}
    ]

    chunks = Stream.concat(tools, done) |> Stream.map(&(JSON.encode!(&1) <> "\n"))
    {metrics, _} = Pi.read(chunks, %{"tools" => ["read"], "version" => "1"})
    assert metrics["tools"] == 300
    assert length(metrics["activity"]) == 256
    refute metrics["complete"]
    refute JSON.encode!(metrics) =~ "private"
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
