defmodule AgentTalk.ProjectTest do
  use ExUnit.Case
  alias AgentTalk.{Config, Prompts, Store, Web}
  @moduletag :tmp_dir
  @cli Path.expand("bin/agent-talk")

  setup %{tmp_dir: dir} do
    {file, raw} = AgentTalk.TestConfig.create(dir)
    root = raw["projects"]["p1"]["directory"]
    git(root, ~w(init -q))
    File.mkdir_p!(Path.join(root, ".agent-talk/tasks"))
    File.mkdir_p!(Path.join(root, ".agent-talk/specs"))
    File.write!(Path.join(root, ".agent-talk/specs/auth.md"), "Sign in once.")
    File.write!(Path.join(root, "agent-talk.toml"), ~s(project_id = "p1"\n))
    task = File.read!("examples/auth/AUTH-1.json") |> JSON.decode!()

    for {id, deps} <- [{"B1", []}, {"B2", ["B1"]}] do
      definition = %{
        task
        | "target" => "api",
          "id" => id,
          "depends_on" => deps,
          "model" => "local",
          "harness" => "test",
          "tools" => []
      }

      File.write!(Path.join(root, ".agent-talk/tasks/#{id}.json"), JSON.encode!(definition))
    end

    commit = commit(root)
    db = Path.join(dir, "history.sqlite3")
    start_supervised!({Store, db})
    start_supervised!({Task.Supervisor, name: AgentTalk.Workers})

    ctx = %{
      root: root,
      config_file: file,
      raw: raw,
      db: db,
      commit: commit,
      catalog: Prompts.load("prompts")
    }

    serve(ctx, raw)
  end

  defp git(dir, args) do
    {out, 0} = System.cmd("git", args, cd: dir)
    String.trim(out)
  end

  defp commit(root) do
    git(root, ~w(add .))

    git(
      root,
      ~w(-c user.name=test -c user.email=test@example.test -c commit.gpgsign=false commit -qm fixture)
    )

    git(root, ~w(rev-parse HEAD))
  end

  defp serve(ctx, raw) do
    File.write!(ctx.config_file, JSON.encode!(raw))
    config = Config.load!(ctx.catalog, ctx.config_file)

    server =
      start_supervised!(
        {Bandit, plug: {Web, config}, ip: {127, 0, 0, 1}, port: 0, startup_log: false},
        id: :http
      )

    {:ok, {_, port}} = ThousandIsland.listener_info(server)

    Map.merge(ctx, %{
      raw: raw,
      env: [{"AGENT_TALK_PORT", to_string(port)}, {"AGENT_TALK_CONFIG", ctx.config_file}]
    })
  end

  defp review(ctx, ids \\ ~w(B1 B2)) do
    stop_supervised!(:http)
    plan = %{"commit" => ctx.commit, "tasks" => ids, "spec" => "auth"}
    serve(ctx, put_in(ctx.raw, ["projects", "p1", "plan"], plan))
  end

  defp cli(ctx, args),
    do: System.cmd(@cli, args, env: ctx.env, cd: ctx.root, stderr_to_stdout: true)

  defp json(ctx, args) do
    {result, 0} = cli(ctx, args)
    JSON.decode!(result)
  end

  test "status discovers the worktree and recovers the explicit order after restart", ctx do
    assert %{"plan" => nil} = json(ctx, ["status"])
    assert {_, 1} = cli(ctx, ["activate"])
    ctx = review(ctx)

    assert %{
             "plan" => %{
               "revision" => rev,
               "tasks" => [
                 %{"id" => "B1", "attempts" => []},
                 %{"id" => "B2", "depends_on" => ["B1"]}
               ]
             }
           } = first = json(ctx, ["activate"])

    assert json(ctx, ["activate"]) == first
    stop_supervised!(Store)
    start_supervised!({Store, ctx.db})
    assert json(%{ctx | root: Path.join(ctx.root, ".agent-talk/tasks")}, ["status"]) == first
    assert git(ctx.root, ~w(status --porcelain)) == ""
    ctx = review(ctx, ["B1"])
    assert json(ctx, ["status"]) == first
    refute json(ctx, ["activate"])["plan"]["revision"] == rev
    assert {[], []} = Store.snapshot()
  end

  test "no fallback to parent config, symlinks, malformed TOML or copied registrations", ctx do
    child = Path.join(ctx.root, "child")
    File.mkdir!(child)
    git(child, ~w(init -q))
    ctx = %{ctx | root: child}
    assert {_, 1} = cli(ctx, ["status"])
    file = Path.join(child, "agent-talk.toml")
    File.ln_s!("../agent-talk.toml", file)
    assert {_, 1} = cli(ctx, ["status"])
    File.rm!(file)

    for content <- [
          ~s(project_id="p1"),
          ~s(project_id="p1"\nother=1),
          ~s(project_id="p1"\nproject_id="p1"),
          "bad"
        ] do
      File.write!(file, content)
      assert {_, 1} = cli(ctx, ["status"])
    end
  end

  test "reject missing tasks, reversed dependencies and symlinked definitions without replacing a plan",
       ctx do
    ctx = review(ctx)
    plan = json(ctx, ["activate"])

    for ids <- [~w(B1 B3), ~w(B2 B1), ~w(B1 B1)] do
      bad = review(ctx, ids)
      assert {_, 1} = cli(bad, ["activate"])
      assert json(bad, ["status"]) == plan
    end

    path = Path.join(ctx.root, ".agent-talk/tasks/B2.json")
    File.rm!(path)
    File.ln_s!("B1.json", path)
    bad = review(%{ctx | commit: commit(ctx.root)})
    assert {_, 1} = cli(bad, ["activate"])
    assert json(bad, ["status"]) == plan
  end
end
