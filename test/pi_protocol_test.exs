defmodule AgentTalk.Harness.Pi.ProtocolTest do
  use ExUnit.Case, async: true
  alias AgentTalk.Harness.Pi.Protocol

  @input "Check 🐣\n"
  @user %{role: "user", content: [%{type: "text", text: @input}]}
  @call %{type: "toolCall", id: "c", name: "read", arguments: %{path: "idea"}}
  @update %{type: "toolcall_end", contentIndex: 0, toolCall: @call}
  @request %{role: "assistant", content: [@call], stopReason: "toolUse", usage: %{input: 1}}
  @result %{role: "toolResult", toolCallId: "c", toolName: "read", content: [], isError: false}
  @reply %{
    role: "assistant",
    content: [%{type: "text", text: "OK Done."}],
    stopReason: "stop",
    usage: %{input: 2}
  }

  defp transcript(request \\ @request, reply \\ @reply) do
    [
      %{type: "session", id: "test"},
      %{type: "agent_start"},
      %{type: "turn_start"},
      %{type: "message_end", message: @user},
      %{type: "message_update", usage: %{}, assistantMessageEvent: @update},
      %{type: "message_end", message: request},
      %{type: "tool_execution_start", toolCallId: "c", toolName: "read", args: @call.arguments},
      %{
        type: "tool_execution_end",
        toolCallId: "c",
        toolName: "read",
        result: %{content: []},
        isError: false
      },
      %{type: "message_end", message: @result},
      %{type: "turn_end", message: request, toolResults: [@result]},
      %{type: "turn_start"},
      %{type: "message_end", message: reply},
      %{type: "turn_end", message: reply, toolResults: []},
      %{type: "agent_end", messages: [@user, request, @result, reply], willRetry: false},
      %{type: "agent_settled", aborted: false}
    ]
  end

  defp encode(events), do: Enum.map_join(events, &(JSON.encode!(&1) <> "\n"))

  defp parse(chunks) do
    chunks |> Enum.reduce(Protocol.new(@input), &Protocol.push/2) |> Protocol.finish()
  end

  defp assert_invalid(events) do
    assert %{verdict: "ERR", reason: "Invalid or incomplete Pi stream"} = parse([encode(events)])
  end

  test "chunk boundaries including partial UTF-8 do not change the result" do
    bytes = encode(transcript())
    expected = parse([bytes])
    assert %{verdict: "OK", output: "OK Done.", input_tokens: 3, tool_calls: 1} = expected
    assert parse(for(<<byte <- bytes>>, do: <<byte>>)) == expected
  end

  test "reject mixed, truncated or malformed streams" do
    bytes = encode(transcript())

    for stream <- [
          String.replace(bytes, "Check", "Other"),
          bytes <> bytes,
          String.trim_trailing(bytes),
          "bad\n" <> bytes,
          bytes <> "{"
        ] do
      assert %{verdict: "ERR", reason: "Invalid or incomplete Pi stream"} = parse([stream])
    end
  end

  test "only stream updates are optional in this transcript" do
    for {event, i} <- Enum.with_index(transcript()) do
      events = List.delete_at(transcript(), i)

      if event.type == "message_update" do
        assert %{verdict: "OK"} = parse([encode(events)])
      else
        assert_invalid(events)
      end
    end
  end

  test "completed calls must match the block at the declared index" do
    for patch <- [
          %{id: "other"},
          %{arguments: %{}},
          %{arguments: []},
          %{name: 1},
          %{id: false},
          %{type: "text"}
        ] do
      update = %{@update | toolCall: Map.merge(@call, patch)}
      assert_invalid(replace_event("message_update", %{assistantMessageEvent: update}))
    end

    assert_invalid(
      replace_event("message_update", %{assistantMessageEvent: %{@update | contentIndex: 1}})
    )
  end

  test "contradictory execution and terminal events cannot pass" do
    for {type, patch} <- [
          {"message_update", %{assistantMessageEvent: nil}},
          {"tool_execution_start", %{args: %{}}},
          {"tool_execution_end", %{isError: true}},
          {"tool_execution_end", %{result: nil}},
          {"turn_end", %{toolResults: [%{@result | toolCallId: "other"}]}},
          {"turn_end", %{message: %{@request | content: []}}},
          {"agent_end", %{messages: []}}
        ],
        do: assert_invalid(replace_event(type, patch))
  end

  defp replace_event(type, patch) do
    events = transcript()
    List.update_at(events, Enum.find_index(events, &(&1.type == type)), &Map.merge(&1, patch))
  end

  test "matching transcripts still require valid stop reasons, content and token totals" do
    assert_invalid(transcript(Map.delete(@request, :stopReason)))
    assert_invalid(transcript(%{@request | stopReason: "unknown"}))
    assert_invalid(transcript(@request, %{@reply | content: [%{type: "text"}]}))
    assert_invalid(transcript(@request, %{@reply | usage: %{input: 0.5}}))
    assert_invalid(transcript(@request, %{@reply | usage: %{input: 9_223_372_036_854_775_807}}))
  end
end
