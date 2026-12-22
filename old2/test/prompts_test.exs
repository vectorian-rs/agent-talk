defmodule AgentTalk.PromptsTest do
  use ExUnit.Case, async: true
  alias AgentTalk.Prompts

  test "manual selection uses only explicit parts" do
    catalog = Prompts.load("prompts")

    for stage <-
          ~w(plan/create-plan build/implement build/simplify-implementation build/verify deploy/release deploy/troubleshoot-incident) do
      {:ok, basic} = Prompts.compose(catalog, [stage])
      assert basic.parts == [stage]
      {:ok, styled} = Prompts.compose(catalog, [stage, "base/standard-english"])
      assert styled.parts == ["base/standard-english" | basic.parts]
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
    {:ok, basic} = Prompts.compose(catalog, ["build/verify"])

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
      {:ok, result} = Prompts.compose(catalog, ["build/verify" | extras])
      assert result.parts == basic.parts ++ extras

      assert result.prompt ==
               basic.prompt <>
                 "\n" <> Enum.map_join(extras, "\n", &Map.fetch!(catalog.files, &1).body)
    end
  end

  test "verification methods load only when selected and combine with TLA+" do
    catalog = Prompts.load("prompts")
    {:ok, basic} = Prompts.compose(catalog, ["build/verify"])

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
      {:ok, result} = Prompts.compose(catalog, ["build/verify" | parts])
      assert result.parts == basic.parts ++ parts

      for key <- parts do
        refute basic.prompt =~ Map.fetch!(catalog.files, key).body
        assert result.prompt =~ Map.fetch!(catalog.files, key).body
      end
    end
  end

  test "TLA+ applies to modeling and verification without selecting a Rust stack" do
    catalog = Prompts.load("prompts")

    for stage <- ~w(build/implement build/verify) do
      {:ok, plain} = Prompts.compose(catalog, [stage])
      {:ok, model} = Prompts.compose(catalog, [stage, "verification/tla", "tooling/mise"])
      assert model.parts == plain.parts ++ ["verification/tla", "tooling/mise"]
      assert model.prompt =~ "tla-checker"
      refute plain.prompt =~ "tla-checker"
    end
  end

  test "TLA+ author and verifier compose independently and replay" do
    catalog = Prompts.load("prompts")

    for {profile, activity, method, other} <- [
          {"@create-tla", "build/create-formal-verification", "verification/create-tla",
           "verification/verify-tla"},
          {"@verify-tla", "build/verify", "verification/verify-tla", "verification/create-tla"}
        ] do
      assert {:ok, pack} = Prompts.compose(catalog, [profile])

      assert pack.stage == "build"
      assert pack.parts == ["base/standard-english", activity, method, "tooling/mise"]
      assert pack.prompt =~ catalog.files[method].body
      refute pack.prompt =~ catalog.files[other].body
      refute "verification/tla" in pack.parts

      assert {:ok, manual} = Prompts.compose(catalog, [activity, method])
      assert manual.parts == [activity, method]
      assert Prompts.replay!("prompts", Prompts.manifest(pack)).prompt == pack.prompt
    end
  end

  test "reject mixed TLA+ roles and mismatched activities after expanding profiles" do
    catalog = Prompts.load("prompts")

    for parts <- [
          ~w(@create-tla verification/verify-tla),
          ~w(@verify-tla verification/create-tla),
          ~w(@verify-tla verification/tla),
          ~w(@create-tla verification/tla),
          ~w(@verify-protocol verification/verify-tla),
          ~w(@build verification/create-tla),
          ~w(build/verify verification/create-tla),
          ~w(build/create-formal-verification verification/verify-tla),
          ~w(build/verify verification/tla stacks/rust verification/verify-tla),
          ~w(deploy/release verification/create-tla)
        ] do
      assert :error = Prompts.compose(catalog, parts)
    end
  end

  test "profiles separate selected guidance from stack-specific permissions" do
    catalog = Prompts.load("prompts")

    for {name, profile} <- catalog.profiles do
      assert {:ok, pack} = Prompts.compose(catalog, ["@" <> name])
      assert pack.allowed_tools == profile["allowed_tools"]
      assert Enum.filter(pack.parts, &String.starts_with?(&1, "base/")) == profile["base"]

      assert Enum.filter(pack.parts, &String.starts_with?(&1, "tooling/")) ==
               Enum.map(profile["guidance"], &("tooling/" <> &1))

      content = Enum.map_join(pack.components, "\n", &File.read!(Path.join("prompts", &1)))
      assert String.starts_with?(pack.prompt, content)
      assert pack.digest == Prompts.hash(pack.prompt)
    end

    assert {:ok, rust} = Prompts.compose(catalog, ~w(@build roles/backend stacks/rust))
    assert rust.prompt =~ "Allowed tools: git, fd, rg, mise, jq, cargo."
    refute "tooling/cargo" in rust.parts
    assert "tooling/mise" in rust.parts
    refute rust.prompt =~ "# Bun"
    assert {:ok, plan} = Prompts.compose(catalog, ["@plan"])
    assert plan.prompt =~ "Allowed tools: none."
    assert :error = Prompts.compose(catalog, ["@build", "tooling/gh"])
    assert :error = Prompts.compose(catalog, ["@missing"])
    assert :error = Prompts.compose(catalog, ["@build", "stacks/unknown"])
  end

  @tag :tmp_dir
  test "pin the catalog and reject altered configuration or prompt bytes", %{tmp_dir: dir} do
    File.cp_r!("prompts", dir)
    %{config: name, config_digest: digest} = Prompts.load(dir)
    wrong = binary_part(digest, 0, 12) <> String.duplicate("0", 52)
    assert_raise ArgumentError, ~r/changed config/, fn -> Prompts.load(dir, wrong) end
    config = Path.join(dir, name)
    bytes = File.read!(config)
    File.write!(config, bytes <> " ")
    assert_raise ArgumentError, ~r/changed config/, fn -> Prompts.load(dir) end
    File.write!(config, bytes)
    path = Path.join(dir, Prompts.load(dir).files["base/ponytail"].path)
    File.write!(path, "changed")
    assert_raise ArgumentError, ~r/invalid prompt/, fn -> Prompts.load(dir) end
  end

  test "replay the stage-based TLA+ verifier with its original manifest" do
    manifest = %{
      "config" => "086b051db85b-config.json",
      "config_digest" => "086b051db85bd7034640612b1a850e4b90853b22c95242c74ea2e2e1e807a404",
      "renderer" => "markdown-v1",
      "profile" => "verify-tla",
      "stage" => "verify",
      "allowed_tools" => ~w(git rg mise java tla),
      "components" => ~w(base/df486f2ddaf8-standard-english.md stages/38ffc10239db-verify.md
                        verification/b3820067341c-verify-tla.md tooling/b4f687e4971d-mise.md),
      "digest" => "0bffe09b63497021d7739638c263e0eaa8bd2c4818d063a28ff3153377859e85"
    }

    assert Prompts.replay!("prompts", manifest).prompt =~
             "# Independently verify a TLA+ specification"
  end

  test "replay a manual activity from the previous pinned catalog" do
    digest = "ad2aebb85ee4b12c91ea22bf7ea79b2abfba4dad55b902b8481e8d24278291e4"
    {:ok, prior} = Prompts.compose(Prompts.load("prompts", digest), ~w(verify stacks/elixir))
    assert Prompts.replay!("prompts", Prompts.manifest(prior)).prompt == prior.prompt
    assert :error = Prompts.compose(Prompts.load("prompts"), ~w(verify stacks/elixir))
  end

  test "replay a pre-explicit-base attempt from its recorded paths without Git" do
    manifest = %{
      "config" => "4155704749c9-config.json",
      "stage" => "plan",
      "profile" => "plan",
      "allowed_tools" => [],
      "components" =>
        ~w(base/8843e07b0273-ponytail.md base/df486f2ddaf8-standard-english.md stages/5d91d5c4b7f1-plan.md),
      "digest" => "8c7aaa10ea309bfc53147837a33b077dfdb907f7d95e40018cc3d9f871f0d07d"
    }

    %{prompt: prompt, files: files} = Prompts.replay!("prompts", manifest)
    assert byte_size(prompt) == 1280
    assert Prompts.hash(prompt) == manifest["digest"]
    assert Enum.map(files, & &1.path) == manifest["components"]

    assert Enum.map(files, & &1.body) ==
             Enum.map(manifest["components"], &File.read!("prompts/" <> &1))
  end

  @tag :tmp_dir
  test "replay verifies the configuration, renderer, policy, order and exact files", %{
    tmp_dir: dir
  } do
    File.cp_r!("prompts", dir)
    catalog = Prompts.load(dir)

    for selection <- [
          ~w(@build roles/backend stacks/rust),
          ~w(@verify-change stacks/elixir),
          ~w(plan/create-plan base/standard-english team/handoff),
          ~w(build/verify)
        ] do
      {:ok, pack} = Prompts.compose(catalog, selection)
      manifest = Prompts.manifest(pack)
      assert manifest["renderer"] == "markdown-v1"
      assert manifest["config_digest"] == Prompts.hash(File.read!(Path.join(dir, pack.config)))
      assert Prompts.replay!(dir, manifest).prompt == pack.prompt
    end

    {:ok, build} = Prompts.compose(catalog, ~w(@build stacks/rust))
    manifest = Prompts.manifest(build)

    for {key, value} <- [
          {"renderer", "unknown"},
          {"config_digest", String.duplicate("0", 64)},
          {"config", "../" <> build.config},
          {"allowed_tools", []},
          {"digest", "changed"},
          {"components", Enum.reverse(build.components)},
          {"components", ["../local"]},
          {"profile", "verify-change"},
          {"stage", "verify"}
        ] do
      assert_raise ArgumentError, fn -> Prompts.replay!(dir, Map.put(manifest, key, value)) end
    end

    path = Path.join(dir, hd(build.components))
    File.write!(path, "changed")
    assert_raise ArgumentError, fn -> Prompts.replay!(dir, manifest) end
    File.rm!(path)
    assert_raise File.Error, fn -> Prompts.replay!(dir, manifest) end
  end

  @tag :tmp_dir
  test "concurrent publication preserves both catalogs and never replaces a conflicting file", %{
    tmp_dir: dir
  } do
    File.cp_r!("prompts", dir)
    old = Prompts.load(dir)
    {:ok, prior} = Prompts.compose(old, ~w(@plan))
    body = "# New plan\n" <> String.duplicate("x", 100_000)
    File.write!(Path.join(dir, "plan/create-plan.md"), body)

    digests =
      1..8
      |> Task.async_stream(fn _ -> Mix.Tasks.Prompts.Hash.publish!(dir) end, max_concurrency: 8)
      |> Enum.map(fn {:ok, digest} -> digest end)
      |> Enum.uniq()

    assert [digest] = digests
    current = Prompts.load(dir, digest)
    assert current.files["plan/create-plan"].body == body
    {:ok, revised} = Prompts.compose(current, ~w(@plan))
    refute revised.digest == prior.digest
    assert Prompts.replay!(dir, Prompts.manifest(revised)).prompt == revised.prompt
    assert Prompts.replay!(dir, Prompts.manifest(prior)).prompt == prior.prompt

    {:ok, unchanged} = Prompts.compose(old, ~w(build/verify))
    {:ok, same} = Prompts.compose(current, ~w(build/verify))
    assert same.digest == unchanged.digest
    refute same.config_digest == unchanged.config_digest
    assert Prompts.load(dir) == old
    assert Path.wildcard(Path.join(dir, "**/*.tmp"), match_dot: true) == []

    for path <- [current.config, current.files["plan/create-plan"].path] do
      target = Path.join(dir, path)
      bytes = File.read!(target)
      File.write!(target, "conflict")
      assert_raise Mix.Error, ~r/content conflict/, fn -> Mix.Tasks.Prompts.Hash.publish!(dir) end
      assert File.read!(target) == "conflict"
      File.write!(target, bytes)
    end

    File.rm!(Path.join(dir, old.files["plan/create-plan"].path))
    assert_raise File.Error, fn -> Prompts.replay!(dir, Prompts.manifest(prior)) end
    assert Prompts.replay!(dir, Prompts.manifest(revised)).prompt == revised.prompt
  end

  @tag :tmp_dir
  test "reject ambiguous pins before publishing a configuration", %{tmp_dir: dir} do
    File.cp_r!("prompts", dir)
    catalog = Prompts.load(dir)
    bytes = File.read!(Path.join(dir, catalog.config))
    path = catalog.files["plan/create-plan"].path
    draft = String.replace(bytes, JSON.encode!(path), ~s("#{path}": "conflict", "#{path}"))
    before = Path.wildcard(Path.join(dir, "*-config.json"))

    assert_raise ArgumentError, ~r/duplicate key/, fn ->
      Mix.Tasks.Prompts.Hash.publish!(dir, draft)
    end

    assert before == Path.wildcard(Path.join(dir, "*-config.json"))
  end

  @tag :tmp_dir
  test "catalog files must not be symlinks", %{tmp_dir: dir} do
    File.cp_r!("prompts", dir)
    path = Prompts.load(dir).files["plan/create-plan"].path
    File.rm!(Path.join(dir, path))
    File.ln_s!(Path.expand("prompts/" <> path), Path.join(dir, path))
    assert_raise ArgumentError, ~r/invalid file/, fn -> Prompts.load(dir) end
  end

  test "unknown, repeated and out-of-scope selections fail" do
    catalog = Prompts.load("prompts")

    for parts <- [
          [],
          ["other"],
          ["build/verify", "../local"],
          ["plan/create-plan", "build/implement"],
          ["build/implement", "roles/backend", "roles/backend"],
          ["plan/create-plan", 1]
        ] do
      assert :error = Prompts.compose(catalog, parts)
    end
  end

  test "adding guidance changes the digest without granting another tool" do
    catalog = Prompts.load("prompts")
    {:ok, first} = Prompts.compose(catalog, ~w(@build stacks/rust))
    changed = put_in(catalog.profiles["build"]["guidance"], ["mise", "cargo"])
    {:ok, second} = Prompts.compose(changed, ~w(@build stacks/rust))
    assert first.allowed_tools == second.allowed_tools
    refute first.digest == second.digest
    assert second.prompt =~ "# Cargo"
    assert :error = Prompts.compose(changed, ~w(@build stacks/astro))
  end
end
