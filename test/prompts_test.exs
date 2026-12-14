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

  test "Astro and tooling compose independently and preserve selection order" do
    catalog = Prompts.load("prompts")
    {:ok, basic} = Prompts.compose(catalog, ["verify"])

    for extras <- [
          ~w(stacks/astro),
          ~w(tooling/mise),
          ~w(tooling/bun),
          ~w(tooling/git),
          ~w(tooling/gh),
          ~w(tooling/jq),
          ~w(tooling/ast-grep),
          ~w(tooling/git tooling/gh tooling/jq),
          ~w(tooling/fd),
          ~w(tooling/rg),
          ~w(tooling/rtk),
          ~w(tooling/hashline),
          ~w(tooling/fd tooling/rg tooling/rtk tooling/hashline),
          ~w(roles/frontend stacks/astro tooling/mise tooling/bun)
        ] do
      {:ok, result} = Prompts.compose(catalog, ["verify" | extras])
      assert result.parts == basic.parts ++ extras

      assert result.prompt ==
               basic.prompt <>
                 "\n" <> Enum.map_join(extras, "\n", &Map.fetch!(catalog.files, &1).body)
    end
  end

  test "verification methods load only when selected and combine with TLA+" do
    catalog = Prompts.load("prompts")
    {:ok, basic} = Prompts.compose(catalog, ["verify"])

    for methods <- [
          ~w(unit),
          ~w(integration),
          ~w(performance),
          ~w(property),
          ~w(mutation),
          ~w(simulation),
          ~w(property mutation),
          ~w(formal),
          ~w(unit integration),
          ~w(formal tla)
        ] do
      parts = Enum.map(methods, &("verification/" <> &1))
      {:ok, result} = Prompts.compose(catalog, ["verify" | parts])
      assert result.parts == basic.parts ++ parts

      for key <- parts do
        refute basic.prompt =~ Map.fetch!(catalog.files, key).body
        assert result.prompt =~ Map.fetch!(catalog.files, key).body
      end
    end
  end

  test "TLA+ applies to modeling and verification without selecting a Rust stack" do
    catalog = Prompts.load("prompts")

    for stage <- ~w(build verify) do
      {:ok, plain} = Prompts.compose(catalog, [stage])
      {:ok, model} = Prompts.compose(catalog, [stage, "verification/tla", "tooling/mise"])
      assert model.parts == plain.parts ++ ["verification/tla", "tooling/mise"]
      assert model.prompt =~ "tla-checker"
      refute plain.prompt =~ "tla-checker"
    end
  end

  test "profiles resolve exact ordered files and cannot accept extra parts" do
    catalog = Prompts.load("prompts")

    for {name, profile} <- catalog.profiles do
      assert {:ok, pack} = Prompts.compose(catalog, ["@" <> name])
      assert pack.allowed_tools == profile["allowed_tools"]

      assert Enum.filter(pack.parts, &String.starts_with?(&1, "tooling/")) ==
               Enum.map(pack.allowed_tools, &("tooling/" <> &1))

      content = Enum.map_join(pack.components, "\n", &File.read!(Path.join("prompts", &1)))
      assert String.starts_with?(pack.prompt, content)
      assert pack.digest == Prompts.hash(pack.prompt)
    end

    assert {:ok, rust} = Prompts.compose(catalog, ["@build-rust"])
    assert rust.prompt =~ "Allowed tools: git, fd, rg, mise, cargo, jq."
    assert rust.prompt =~ "# Cargo"
    refute rust.prompt =~ "# Bun"
    assert {:ok, plan} = Prompts.compose(catalog, ["@plan"])
    assert plan.prompt =~ "Allowed tools: none."
    assert :error = Prompts.compose(catalog, ["@build-rust", "tooling/gh"])
    assert :error = Prompts.compose(catalog, ["@missing"])
    assert :error = Prompts.compose(catalog, ["@plan", "roles/backend"])
  end

  @tag :tmp_dir
  test "invalid profiles prevent startup", %{tmp_dir: dir} do
    File.cp_r!("prompts/base", Path.join(dir, "base"))
    File.cp_r!("prompts/stages", Path.join(dir, "stages"))
    File.cp_r!("prompts/tooling", Path.join(dir, "tooling"))

    for {parts, tools} <- [
          {["missing"], []},
          {["plan"], ["missing"]},
          {["plan"], ["git", "git"]},
          {["plan", "tooling/git"], []}
        ] do
      profile = %{"bad" => %{"parts" => parts, "allowed_tools" => tools}}
      File.write!(Path.join(dir, "profiles.json"), JSON.encode!(profile))
      assert_raise ArgumentError, ~r/invalid prompt profile/, fn -> Prompts.load(dir) end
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
