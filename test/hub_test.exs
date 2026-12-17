defmodule AgentTalk.HubTest do
  use ExUnit.Case
  alias AgentTalk.{Prompts, Store, Web}

  setup do
    start_supervised!({Store, ":memory:"})
    catalog = Prompts.load("prompts")

    server =
      start_supervised!(
        {Bandit, plug: {Web, catalog}, ip: {127, 0, 0, 1}, port: 0, startup_log: false}
      )

    {:ok, {_, port}} = ThousandIsland.listener_info(server)

    %{
      env: [{"AGENT_TALK_PORT", Integer.to_string(port)}, {"AGENT_TALK_PIN", nil}],
      catalog: catalog
    }
  end

  test "the hub recomposes a local plan preview from public selectors alone", %{
    env: env,
    catalog: catalog
  } do
    project = JSON.decode!(File.read!("examples/project.json"))
    tasks = JSON.decode!(File.read!("examples/plan.json"))
    preview = AgentTalk.Plan.preview!(catalog, project, tasks, "B1")

    {response, 0} =
      System.cmd(Path.expand("bin/agent-talk"), ["compose" | preview.parts], env: env)

    composed = JSON.decode!(response)
    assert composed["prompt"] == preview.prompt
    assert composed["digest"] == preview.digest
    assert composed["stage"] == "build"
    refute response =~ "Three spaces"
    assert {[], []} == Store.snapshot()
  end

  test "one hub serves two projects and preserves command status", %{env: env, catalog: catalog} do
    assert {"", 7} =
             System.cmd(Path.expand("bin/agent-talk"), ~w(track p1 a1 t1 -- sh -c) ++ ["exit 7"],
               env: env
             )

    {preview, 0} =
      System.cmd(
        Path.expand("bin/agent-talk"),
        ~w(compose build/verify roles/backend stacks/rust),
        env: env
      )

    %{"digest" => pin, "prompt" => prompt} = JSON.decode!(preview)

    cmd =
      "printf 'private example' | bin/agent-talk run p2 a2 t2 build/verify roles/backend stacks/rust -- cat"

    {out, 0} =
      System.cmd("bash", ["-c", cmd],
        env: List.keystore(env, "AGENT_TALK_PIN", 0, {"AGENT_TALK_PIN", pin})
      )

    assert out == prompt <> "\n# Task\n\nprivate example\n"
    {groups, recent} = Store.snapshot()

    assert [
             ["p2", "a2", "build", ^pin, 1, 1, 1, _, 0, 0],
             ["p1", "a1", "track", "-", 1, 1, 0, _, 0, 0]
           ] =
             groups

    assert length(recent) == 2
    page = Plug.Test.conn(:get, "http://127.0.0.1/") |> Web.call(catalog)
    assert page.status == 200
    assert page.resp_body =~ "p1"
    assert page.resp_body =~ "p2"
    refute page.resp_body =~ "private example"
    refute page.resp_body =~ "exit 7"
  end

  @tag :tmp_dir
  test "a profile runs exactly the reviewed composition", %{env: env, tmp_dir: dir} do
    {preview, 0} =
      System.cmd(Path.expand("bin/agent-talk"), ~w(compose @build roles/frontend stacks/astro),
        env: env
      )

    %{"digest" => pin, "prompt" => prompt, "components" => files} = JSON.decode!(preview)
    assert Enum.any?(files, &String.ends_with?(&1, "-astro.md"))
    assert prompt =~ "Allowed tools: git, fd, rg, mise, jq, bun."
    cli = Path.expand("bin/agent-talk")

    {out, 0} =
      System.cmd(
        "bash",
        [
          "-c",
          ~S(printf task | "$1" run p a t @build roles/frontend stacks/astro -- cat),
          "test",
          cli
        ],
        cd: dir,
        env: List.keystore(env, "AGENT_TALK_PIN", 0, {"AGENT_TALK_PIN", pin})
      )

    assert out == prompt <> "\n# Task\n\ntask\n"
    assert {_, [["p", "a", "t", "build", ^pin | _]]} = Store.snapshot()
  end

  @tag :tmp_dir
  test "a stale pin blocks execution before the command starts", %{env: env, tmp_dir: dir} do
    script = ~S(printf 'example' | bin/agent-talk run p1 a1 t1 plan/create-plan -- touch "$1")
    marker = Path.join(dir, "started")

    {_, status} =
      System.cmd("bash", ["-c", script, "test", marker],
        stderr_to_stdout: true,
        env: List.keystore(env, "AGENT_TALK_PIN", 0, {"AGENT_TALK_PIN", "stale"})
      )

    refute status == 0
    refute File.exists?(marker)
    assert {[], []} == Store.snapshot()
  end

  @tag :tmp_dir
  test "a restart preserves recorded results", %{tmp_dir: dir} do
    path = Path.join(dir, "history.sqlite3")
    stop_supervised!(Store)
    start_supervised!({Store, path})
    id = Store.record(~w(p1 a1 t1), "track", "-")
    assert Store.finish(id, 0)
    before = Store.snapshot()
    stop_supervised!(Store)
    start_supervised!({Store, path})
    assert before == Store.snapshot()
  end

  @tag :tmp_dir
  test "Pi JSONL passes only the answer to stdout and links counters to the pinned manifest", %{
    env: env,
    tmp_dir: dir
  } do
    cli = Path.expand("bin/agent-talk")
    events = Path.join(dir, "example.jsonl")

    msg = %{
      role: "assistant",
      provider: "local",
      model: "test",
      content: [%{type: "text", text: "answer"}],
      usage: %{input: 42, output: 1, cacheRead: 0, cacheWrite: 0}
    }

    stream = [
      %{type: "session", cwd: "private"},
      %{type: "agent_start"},
      %{type: "turn_start"},
      %{type: "message_end", message: msg},
      %{type: "message_end", message: msg},
      %{type: "agent_settled"}
    ]

    File.write!(events, Enum.map_join(stream, &(JSON.encode!(&1) <> "\n")))

    script =
      ~S(printf 'private task' | "$1" --pi-json run p a t @plan -- sh -c 'cat >/dev/null; cat "$1"; exit 7' fixture "$2" 2>log)

    assert {"answer", 7} =
             System.cmd("bash", ["-c", script, "trial", cli, events], env: env, cd: dir)

    ["attempt", id] = File.read!(Path.join(dir, "log")) |> String.split()
    {out, 0} = System.cmd(cli, ["show", id], env: env)
    refute out =~ "private"
    refute out =~ "answer"

    assert %{
             "exit" => 7,
             "pi" => %{"input" => 42, "messages" => 1, "complete" => true},
             "model_input" => "unknown",
             "manifest" =>
               %{"profile" => "plan", "config" => name, "components" => [_, _, stage]} = manifest
           } = JSON.decode!(out)

    assert manifest["config_digest"] == Application.fetch_env!(:agent_talk, :catalog_digest)
    assert name == Prompts.config_name(manifest["config_digest"])
    assert manifest["renderer"] == "markdown-v1"
    assert Prompts.replay!("prompts", manifest).prompt =~ "# Create a plan"
    assert String.ends_with?(stage, "-plan.md")
    refute Store.finish(id, 0)
  end

  test "an interrupted attempt stays unknown; completion is single use" do
    id = Store.record(~w(p1 a1 t1), "track", "-")
    assert {_, [[_, _, _, _, _, _, nil, nil, nil]]} = Store.snapshot()
    refute Store.assess(id, "verified")
    assert Store.finish(id, 1)
    refute Store.finish(id, 0)
  end

  test "assessment requires an explicit decision and cannot be overwritten", %{env: env} do
    id = Store.record(~w(p1 a1 t1), "track", "-")
    assert Store.finish(id, 0)
    assert {"", 0} = System.cmd(Path.expand("bin/agent-talk"), ["assess", id, "failed"], env: env)
    refute Store.assess(id, "verified")
    assert {[[_, _, _, _, 1, 1, 1, _, 1, 0]], [row]} = Store.snapshot()
    assert List.last(row) == "failed"
  end

  test "invalid requests and stale pins do not start a task", %{catalog: catalog} do
    req = %{"labels" => ~w(p1 a1 t1), "parts" => ["build/implement"], "pin" => ""}

    for invalid <- [
          %{req | "labels" => ["/path", "a", "t"]},
          %{req | "pin" => "old"},
          Map.put(req, "task_body", "text"),
          %{req | "parts" => ["unknown"]}
        ] do
      conn =
        Plug.Test.conn(:post, "http://127.0.0.1/start", JSON.encode!(invalid))
        |> Plug.Conn.put_req_header("content-type", "application/json")

      assert Web.call(conn, catalog).status == 400
    end

    assert Plug.Test.conn(:get, "http://invalid.test/")
           |> Web.call(catalog)
           |> Map.fetch!(:status) == 403

    assert {[], []} == Store.snapshot()
  end
end
