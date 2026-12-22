defmodule AgentTalk.DiagnosticsTest do
  use ExUnit.Case, async: true
  alias AgentTalk.Diagnostics

  test "hints survive split bytes, invalid UTF-8 and repeated matches without retaining text" do
    bytes = <<255>> <> "unknown model\r\nprivate-timeout\ntimeout"
    result = Diagnostics.read(for <<byte <- bytes>>, do: <<byte>>)
    assert result.categories == ["model_not_found", "timeout"]
    assert result.lines == 3
    assert result.bytes == byte_size(bytes)
    assert result.last_event_ms >= result.first_event_ms
    refute JSON.encode!(result) =~ "private-"

    assert %{first_event_ms: nil, last_event_ms: nil, bytes: 0, lines: 0, complete: true} =
             Diagnostics.read([])
  end
end
