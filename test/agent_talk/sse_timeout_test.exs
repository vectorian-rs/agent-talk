defmodule AgentTalk.SSETimeoutTest do
  use ExUnit.Case, async: true

  import ExUnit.CaptureLog

  test "socket read timeouts stay queued for the connection handler, without a warning" do
    {conn, log} = stream_log([:read_timeout, {:sse_message, "after-timeout"}])
    refute log =~ "sse_unknown_message"
    assert conn.resp_body =~ "data: after-timeout"
    # Thousand Island re-arms the keep-alive idle timeout from this message.
    assert_received :read_timeout
  end

  test "other unknown SSE messages still warn" do
    {_conn, log} = stream_log([:unexpected_sse_message])
    assert log =~ "sse_unknown_message"
  end

  defp stream_log(messages) do
    with_log(fn ->
      conn =
        Plug.Test.conn(:get, "/mcp")
        |> Anubis.SSE.Streaming.prepare_connection()

      Enum.each(messages, &send(self(), &1))
      send(self(), :close_sse)
      Anubis.SSE.Streaming.start(conn, self(), "timeout-regression")
    end)
  end
end
