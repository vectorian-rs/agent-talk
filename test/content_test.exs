defmodule AgentTalk.ContentTest do
  use ExUnit.Case, async: true
  alias AgentTalk.Content

  test "canonical JSON preserves list order and sorts nested maps" do
    assert Content.definition(%{z: [%{"b" => 1, "a" => 2}, 0], a: true}) ==
             ~s|{"a":true,"z":[{"a":2,"b":1},0]}|
  end
end
