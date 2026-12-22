defmodule AgentTalk.ConfigTest do
  use ExUnit.Case, async: true
  alias AgentTalk.{Config, Plan, Prompts}

  @moduletag :tmp_dir
  setup %{tmp_dir: dir} do
    {file, raw} = AgentTalk.TestConfig.create(dir)
    %{path: file, raw: raw, catalog: Prompts.load("prompts")}
  end

  test "migrate privately without changing settings or replacing either file", ctx do
    source = Path.rootname(ctx.path) <> ".json"
    bytes = JSON.encode!(ctx.raw)
    File.write!(source, bytes)
    File.chmod!(source, 0o600)
    File.rm!(ctx.path)

    ExUnit.CaptureIO.capture_io(fn -> Mix.Tasks.Config.Migrate.run([source]) end)
    assert File.read!(source) == bytes
    assert TomlElixir.decode!(File.read!(ctx.path)) == ctx.raw
    migrated = Config.load!(ctx.catalog, ctx.path)
    assert migrated.pin_key == :crypto.hash(:sha256, ctx.raw["token"])
    File.write!(ctx.path, "# existing config")
    assert_raise File.LinkError, fn -> Mix.Tasks.Config.Migrate.run([source]) end
    assert File.read!(ctx.path) == "# existing config"
  end

  test "share Pi settings across projects without granting a standalone Build command", ctx do
    example = File.read!("examples/config.toml") |> TomlElixir.decode!()

    raw =
      example
      |> put_in(~w(agents pi executable), "/bin/cat")
      |> put_in(~w(projects agent-talk directory), ctx.raw["projects"]["p1"]["directory"])
      |> put_in(~w(projects other), %{
        "directory" => ctx.raw["projects"]["p2"]["directory"],
        "stack" => ["rust"]
      })

    write = fn config -> File.write!(ctx.path, TomlElixir.encode!(config)) end
    write.(raw)
    config = Config.load!(ctx.catalog, ctx.path)
    app = config.projects["agent-talk"]
    assert app.guidance == %{"targets" => %{"app" => ["elixir"]}, "tools" => []}
    assert app.profiles == config.projects["other"].profiles
    assert AgentTalk.Planning.Generation.profiles(app) == ~w(plan verify)
    assert app.profiles["plan"]["pi"]["tools"] == []

    assert app.profiles["build"]["task"] == %{
             "model" => "build",
             "harness" => "pi",
             "version" => "1.10.0",
             "target" => "app",
             "tools" => ~w(read edit write bash)
           }

    pin = Config.pin(config, "agent-talk", "value")
    assert Config.pin(Config.load!(ctx.catalog, ctx.path), "agent-talk", "value") == pin
    refute Config.pin(config, "other", "value") == pin

    for bad <- [
          put_in(raw, ~w(profiles plan agent), "missing"),
          put_in(raw, ~w(profiles plan executable), "/bin/cat"),
          put_in(raw, ~w(agents pi extra), 1),
          put_in(raw, ~w(projects other targets), %{"api" => []}),
          Map.delete(raw, "agents")
        ] do
      write.(bad)
      reject(ctx)
    end
  end

  test "project-specific guidance stays distinct from execution profiles", ctx do
    config = Config.load!(ctx.catalog, ctx.path)
    refute inspect(config, limit: :infinity) =~ ctx.raw["token"]

    for {id, stack} <- [{"p1", "elixir"}, {"p2", "rust"}] do
      project = config.projects[id]

      task = %{
        "id" => "B1",
        "target" => "api",
        "activity" => "build/implement",
        "input" => "example",
        "result" => "change",
        "check" => "verify"
      }

      assert Plan.preview!(ctx.catalog, project.guidance, [task], "B1").parts == [
               "build/implement",
               "stacks/" <> stack
             ]

      assert [%{"retention_days" => 0, "env" => []}] = Map.values(project.profiles)
    end
  end

  test "reject credentials below a Git directory or linked worktree marker", ctx do
    root = Path.dirname(ctx.path)
    nested = Path.join(root, "nested")
    File.mkdir!(nested)
    File.chmod!(nested, 0o700)
    file = Path.join(nested, "config.toml")
    File.rename!(ctx.path, file)
    assert Config.load!(ctx.catalog, file)

    marker = Path.join(root, ".git")
    File.mkdir!(marker)
    reject(%{ctx | path: file})
    File.rmdir!(marker)
    File.write!(marker, "gitdir: /example/worktrees/linked\n")
    reject(%{ctx | path: file})
  end

  test "reject nonprivate files, symlinks, invalid TOML and duplicate IDs", ctx do
    File.chmod!(ctx.path, 0o644)
    reject(ctx)
    File.chmod!(ctx.path, 0o600)
    link = ctx.path <> ".link"
    File.ln_s!(ctx.path, link)
    reject(%{ctx | path: link})
    File.chmod!(Path.dirname(ctx.path), 0o755)
    reject(ctx)
    File.chmod!(Path.dirname(ctx.path), 0o700)

    toml = File.read!(ctx.path)

    for body <- [
          "[",
          JSON.encode!(ctx.raw),
          toml <> "\n[projects.p1]",
          toml <> "\n[projects.p1.profiles.a1]",
          toml <> "\ntimeout_ms = 1000"
        ] do
      File.write!(ctx.path, body)
      reject(ctx)
    end

    File.rm!(ctx.path)
    reject(ctx)
  end

  test "a single invalid registration fails the entire configuration", ctx do
    project = ctx.raw["projects"]["p1"]
    link = ctx.path <> ".dir"
    File.ln_s!(project["directory"], link)

    for bad <- [
          Map.put(ctx.raw, "unexpected", true),
          Map.put(ctx.raw, "otlp_port", "http://example.test"),
          Map.put(ctx.raw, "otlp_port", 0),
          Map.put(ctx.raw, "otlp_port", 65536),
          %{ctx.raw | "token" => "short"},
          %{ctx.raw | "projects" => %{}},
          put_in(ctx.raw, ["projects", "bad/id"], project),
          put_in(ctx.raw, ["projects", "p1", "extra"], true),
          put_in(ctx.raw, ["projects", "p1", "tools"], ["unknown"]),
          put_in(ctx.raw, ["projects", "p1", "targets"], %{"api" => ["unknown"]}),
          put_in(ctx.raw, ["projects", "p1", "profiles"], %{}),
          put_in(ctx.raw, ["projects", "p1", "directory"], "."),
          put_in(ctx.raw, ["projects", "p1", "directory"], link),
          put_in(ctx.raw, ["projects", "p1", "directory"], project["directory"] <> "/.."),
          put_in(ctx.raw, ["projects", "p1", "directory"], link <> "/missing")
        ] do
      File.write!(ctx.path, TomlElixir.encode!(bad))
      reject(ctx)
    end
  end

  test "Pi policy requires a fixed fresh session and exact permitted tools", ctx do
    pi = %{"version" => "1", "provider" => "local", "model" => "v1", "tools" => ["read"]}
    profile = Map.put(ctx.raw["projects"]["p1"]["profiles"]["a1"], "pi", pi)

    write = fn value ->
      File.write!(
        ctx.path,
        TomlElixir.encode!(put_in(ctx.raw, ["projects", "p1", "profiles", "a1"], value))
      )
    end

    write.(profile)
    assert Config.load!(ctx.catalog, ctx.path)

    for level <- ~w(off minimal low medium high xhigh max) do
      write.(put_in(profile, ["pi", "thinking"], level))
      assert Config.load!(ctx.catalog, ctx.path)
    end

    for bad <- [
          put_in(profile, ["pi", "thinking"], "invalid"),
          put_in(profile, ["pi", "thinking"], false),
          put_in(profile, ["pi", "typo"], "high"),
          put_in(profile, ["pi", "tools"], ["unreviewed"]),
          put_in(profile, ["pi", "model"], "--resume"),
          %{profile | "args" => ["--continue"]},
          Map.put(profile, "task", %{
            "harness" => "pi",
            "version" => "1",
            "target" => "api",
            "model" => "v1",
            "tools" => []
          })
        ] do
      write.(bad)
      reject(ctx)
    end
  end

  test "only planned profiles can retain named snapshot files", ctx do
    profile = %{"retention_days" => 1, "retain" => ["changes"], "change_paths" => ["src/file"]}

    task = %{
      "harness" => "test",
      "version" => "1",
      "model" => "test",
      "target" => "api",
      "tools" => []
    }

    write = fn policy ->
      raw = update_in(ctx.raw, ["projects", "p1", "profiles", "a1"], &Map.merge(&1, policy))
      File.write!(ctx.path, TomlElixir.encode!(raw))
    end

    write.(profile)
    reject(ctx)
    planned = Map.put(profile, "task", task)
    write.(planned)
    Config.load!(ctx.catalog, ctx.path)

    for paths <- [
          [],
          ["/absolute"],
          ["../escape"],
          ["src/../file"],
          ["a", "a"],
          ["a/./b"],
          [".git/config"]
        ] do
      write.(%{planned | "change_paths" => paths})
      reject(ctx)
    end
  end

  test "validate fixed command, allowlist and limits", ctx do
    for {key, value} <- [
          {"executable", "cat"},
          {"executable", ctx.path},
          {"executable", ctx.path <> ".missing"},
          {"args", [12]},
          {"args", ["a\0b"]},
          {"env", ["NAME=value"]},
          {"env", ["PATH", "PATH"]},
          {"env", ["AGENT_TALK_CONFIG"]},
          {"env", ["OTEL_EXPORTER_OTLP_HEADERS"]},
          {"env", ["HONEYCOMB_API_KEY"]},
          {"timeout_ms", 0},
          {"timeout_ms", 1.5},
          {"timeout_ms", 86_400_001},
          {"retention_days", -1},
          {"retention_days", 366},
          {"retain", ["output"]},
          {"change_paths", ["../escape"]},
          {"report", "v1"},
          {"shell", true}
        ] do
      bad = put_in(ctx.raw, ["projects", "p1", "profiles", "a1", key], value)
      File.write!(ctx.path, TomlElixir.encode!(bad))
      reject(ctx)
    end
  end

  defp reject(ctx) do
    error = assert_raise ArgumentError, fn -> Config.load!(ctx.catalog, ctx.path) end
    refute Exception.message(error) =~ ctx.raw["token"]
  end
end
