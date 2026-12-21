defmodule AgentTalk.ConfigTest do
  use ExUnit.Case, async: true
  alias AgentTalk.{Config, Plan, Prompts}

  @moduletag :tmp_dir
  setup %{tmp_dir: dir} do
    {file, raw} = AgentTalk.TestConfig.create(dir)
    %{path: file, raw: raw, catalog: Prompts.load("prompts")}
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
    file = Path.join(nested, "config.json")
    File.rename!(ctx.path, file)
    assert Config.load!(ctx.catalog, file)

    marker = Path.join(root, ".git")
    File.mkdir!(marker)
    reject(%{ctx | path: file})
    File.rmdir!(marker)
    File.write!(marker, "gitdir: /example/worktrees/linked\n")
    reject(%{ctx | path: file})
  end

  test "reject nonprivate files, symlinks, invalid JSON and duplicate IDs", ctx do
    File.chmod!(ctx.path, 0o644)
    reject(ctx)
    File.chmod!(ctx.path, 0o600)
    link = ctx.path <> ".link"
    File.ln_s!(ctx.path, link)
    reject(%{ctx | path: link})
    File.chmod!(Path.dirname(ctx.path), 0o755)
    reject(ctx)
    File.chmod!(Path.dirname(ctx.path), 0o700)

    json = JSON.encode!(ctx.raw)

    for body <- [
          "{",
          json <> "{}",
          String.replace(json, ~s("p1":), ~s("p1":{},"p1":)),
          String.replace(json, ~s("a1":), ~s("a1":{},"a1":))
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
      File.write!(ctx.path, JSON.encode!(bad))
      reject(ctx)
    end
  end

  test "Pi policy requires a fixed fresh session and exact permitted tools", ctx do
    pi = %{"version" => "1", "provider" => "local", "model" => "v1", "tools" => ["read"]}
    profile = Map.put(ctx.raw["projects"]["p1"]["profiles"]["a1"], "pi", pi)

    write = fn value ->
      File.write!(
        ctx.path,
        JSON.encode!(put_in(ctx.raw, ["projects", "p1", "profiles", "a1"], value))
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
          put_in(profile, ["pi", "thinking"], nil),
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
      File.write!(ctx.path, JSON.encode!(raw))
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
      File.write!(ctx.path, JSON.encode!(bad))
      reject(ctx)
    end
  end

  defp reject(ctx) do
    error = assert_raise ArgumentError, fn -> Config.load!(ctx.catalog, ctx.path) end
    refute Exception.message(error) =~ ctx.raw["token"]
  end
end
