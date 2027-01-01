defmodule AgentTalk.Harness.Pi.ProtocolTest do
  use ExUnit.Case, async: true
  alias AgentTalk.Harness.Pi.Protocol

  defp transcript(input) do
    user = %{role: "user", content: [%{type: "text", text: input}]}
    reply = %{role: "assistant", content: [%{type: "text", text: "OK Done."}], stopReason: "stop"}

    [
      %{type: "session", id: "test"},
      %{type: "agent_start"},
      %{type: "turn_start"},
      %{type: "message_end", message: user},
      %{type: "message_end", message: reply},
      %{type: "turn_end", message: reply, toolResults: []},
      %{type: "agent_end", messages: [user, reply], willRetry: false},
      %{type: "agent_settled", aborted: false}
    ]
    |> Enum.map_join(fn event -> JSON.encode!(event) <> "\n" end)
  end

  defp parse(chunks, input) do
    chunks |> Enum.reduce(Protocol.new(input), &Protocol.push/2) |> Protocol.finish({:exit, 0})
  end

  test "chunk boundaries including partial UTF-8 do not change the result" do
    input = "Check 🐣\n"
    bytes = transcript(input)
    expected = parse([bytes], input)
    assert %{verdict: "OK", output: "OK Done."} = expected
    assert parse(for(<<byte <- bytes>>, do: <<byte>>), input) == expected
  end

  test "reject mixed, truncated or malformed streams even on a successful exit" do
    bytes = transcript("a")

    for stream <- [transcript("b"), bytes <> bytes, String.trim_trailing(bytes), "bad\n" <> bytes] do
      assert %{verdict: "ERR", reason: "Invalid or incomplete Pi stream"} = parse([stream], "a")
    end
  end
end
