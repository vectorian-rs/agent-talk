defmodule AgentTalk.PromptsTest do
  use ExUnit.Case, async: true
  alias AgentTalk.Prompts

  test "each stage starts with both base prompts; optional parts change the digest" do
    catalog = Prompts.load("prompts")

    for stage <- ~w(plan build simplify verify deploy troubleshoot) do
      {:ok, basic} = Prompts.compose(catalog, [stage])
      assert basic.parts == ["base/ponytail", "base/standard-english", "stages/" <> stage]
      assert basic.digest == Prompts.hash(basic.prompt)

      for stack <- ~w(elixir rust) do
        {:ok, full} =
          Prompts.compose(catalog, [stage, "roles/backend", "stacks/" <> stack, "team/handoff"])

        assert String.starts_with?(full.prompt, basic.prompt)
        refute full.digest == basic.digest
      end
    end
  end

  test "unknown, repeated and out-of-scope selections fail" do
    catalog = Prompts.load("prompts")

    for parts <- [
          [],
          ["other"],
          ["verify", "../local"],
          ["plan", "stages/build"],
          ["build", "roles/backend", "roles/backend"],
          ["plan", 1]
        ] do
      assert :error = Prompts.compose(catalog, parts)
    end
  end

  @tag :tmp_dir
  test "edited prompts need a new filename", %{tmp_dir: dir} do
    File.mkdir_p!(Path.join(dir, "base"))
    File.write!(Path.join(dir, "base/123456789abc-ponytail.md"), "changed")
    assert_raise ArgumentError, fn -> Prompts.load(dir) end
  end
end
