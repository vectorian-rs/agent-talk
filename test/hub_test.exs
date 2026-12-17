defmodule AgentTalk.HubTest do
  use ExUnit.Case
  alias AgentTalk.{Prompts, Store, Web}

  @moduletag :tmp_dir

  setup %{tmp_dir: dir} do
    {file, raw} = AgentTalk.TestConfig.create(dir)
    start_supervised!({Store, ":memory:"})
    catalog = Prompts.load("prompts")
    config = AgentTalk.Config.load!(catalog, file)

    server =
      start_supervised!(
        {Bandit, plug: {Web, config}, ip: {127, 0, 0, 1}, port: 0, startup_log: false}
      )

    {:ok, {_, port}} = ThousandIsland.listener_info(server)

    %{
      env: [
        {"AGENT_TALK_PORT", Integer.to_string(port)},
        {"AGENT_TALK_PIN", nil},
        {"AGENT_TALK_CONFIG", file}
      ],
      config: config,
      token: raw["token"],
      port: port,
      catalog: catalog
    }
  end

  test "a start without credentials is refused before recording anything", %{port: port} do
    url = ~c"http://127.0.0.1:#{port}/start"
    body = JSON.encode!(%{labels: ~w(p1 a1 t1), parts: [], pin: ""})

    assert {:ok, {{_, 401, _}, _, _}} =
             :httpc.request(:post, {url, [], ~c"application/json", body}, [], [])

    assert {[], []} == Store.snapshot()
  end

  test "all API routes authenticate before decoding; invalid submissions have no side effects",
       ctx do
    auth = [{~c"authorization", ~c"Bearer #{ctx.token}"}]

    for route <- ~w(compose start finish show assess) do
      for headers <- [[], [{~c"authorization", ~c"Bearer wrong"}]] do
        assert post(ctx, route, headers, "{") == 401
      end
    end

    valid = %{labels: ~w(p1 a1 t1), parts: [], pin: ""}
    body = JSON.encode!(valid)
    assert post(ctx, "start", [{~c"origin", ~c"https://example.test"} | auth], body) == 403

    for bad <- [
          "{",
          body <> body,
          body <> String.duplicate(" ", 4096),
          String.replace(body, ~s("pin":), ~s("pin":"other","pin":))
        ] do
      assert post(ctx, "start", auth, bad) == 400
    end

    for key <- ~w(executable args env directory command task_body) do
      assert post(ctx, "start", auth, JSON.encode!(Map.put(valid, key, "override"))) == 400
    end

    assert {[], []} == Store.snapshot()
  end

  defp post(ctx, route, headers, body) do
    request = {~c"http://127.0.0.1:#{ctx.port}/#{route}", headers, ~c"application/json", body}
    {:ok, {{_, code, _}, _, response}} = :httpc.request(:post, request, [], body_format: :binary)
    refute response =~ ctx.token
    code
  end

  test "compose --text shows the full reviewed prompt and digest without JSON tooling", %{
    env: env
  } do
    cli = Path.expand("bin/agent-talk")

    for selection <- [~w(build/implement-backend stacks/rust), ~w(@plan)] do
      {json, 0} = System.cmd(cli, ["compose" | selection], env: env)
      %{"parts" => parts, "prompt" => prompt, "digest" => digest} = JSON.decode!(json)
      {text, 0} = System.cmd(cli, ["compose", "--text" | selection], env: env)
      assert text == "Parts: #{Enum.join(parts, ", ")}\n\n#{prompt}\nDigest: #{digest}\n"
      assert digest == Prompts.hash(prompt)
    end

    assert {[], []} == Store.snapshot()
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

  test "one hub serves two projects and preserves command status", %{env: env, config: config} do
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
    page = Plug.Test.conn(:get, "http://127.0.0.1/") |> Web.call(config)
    assert page.status == 200
    assert page.resp_body =~ "p1"
    assert page.resp_body =~ "p2"
    refute page.resp_body =~ "private example"
    refute page.resp_body =~ "exit 7"
  end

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
          ~S(printf task | "$1" run p1 a1 t @build roles/frontend stacks/astro -- cat),
          "test",
          cli
        ],
        cd: dir,
        env: List.keystore(env, "AGENT_TALK_PIN", 0, {"AGENT_TALK_PIN", pin})
      )

    assert out == prompt <> "\n# Task\n\ntask\n"
    assert {_, [["p1", "a1", "build", ^pin | _]]} = Store.snapshot()
  end

  test "missing or stale pins block execution before the command starts", ctx do
    script = ~S(printf 'example' | bin/agent-talk run p1 a1 t1 plan/create-plan -- touch "$1")
    marker = Path.join(ctx.tmp_dir, "started")

    for pin <- [nil, String.duplicate("0", 64)] do
      {output, status} =
        System.cmd("bash", ["-c", script, "test", marker],
          stderr_to_stdout: true,
          env: List.keystore(ctx.env, "AGENT_TALK_PIN", 0, {"AGENT_TALK_PIN", pin})
        )

      refute status == 0
      refute output =~ ctx.token
      refute File.exists?(marker)
      assert {[], []} == Store.snapshot()
    end
  end

  test "invalid credentials, unknown projects and cross-project profiles never launch", ctx do
    {_, path} = List.keyfind(ctx.env, "AGENT_TALK_CONFIG", 0)
    original = File.read!(path)
    wrong = String.duplicate("b", 64)
    marker = Path.join(ctx.tmp_dir, "started")

    for {project, profile, credential} <- [
          {"unknown", "a1", ctx.token},
          {"p1", "a2", ctx.token},
          {"p1", "a1", wrong},
          {"p1", "a1", nil}
        ] do
      if credential do
        File.write!(path, String.replace(original, ctx.token, credential))
      else
        File.rm!(path)
      end

      args = ["track", project, profile, "t", "--", "touch", marker]

      {output, code} =
        System.cmd(Path.expand("bin/agent-talk"), args, env: ctx.env, stderr_to_stdout: true)

      refute code == 0
      refute output =~ ctx.token or output =~ wrong
      refute File.exists?(marker)
      assert Store.snapshot() == {[], []}
    end
  end

  test "the CLI refuses a private config inside the checkout", ctx do
    {_, path} = List.keyfind(ctx.env, "AGENT_TALK_CONFIG", 0)
    File.mkdir!(Path.join(Path.dirname(path), ".git"))

    {error, 1} =
      System.cmd(Path.expand("bin/agent-talk"), ~w(compose @plan),
        env: ctx.env,
        stderr_to_stdout: true
      )

    assert error =~ "invalid private Agent Talk configuration"
    refute error =~ ctx.token
  end

  test "credentials stay out of child environment, dashboard and history", ctx do
    args =
      ~w(track p1 a1 private_label -- sh -c) ++
        [~S(if env | grep -Eq 'deadbeef|AGENT_TALK_CONFIG'; then exit 1; fi)]

    {log, 0} =
      System.cmd(Path.expand("bin/agent-talk"), args, env: ctx.env, stderr_to_stdout: true)

    assert ["attempt", id] = String.split(log)
    page = Web.call(Plug.Test.conn(:get, "http://127.0.0.1/"), ctx.config)
    refute inspect(Store.snapshot(), limit: :infinity) =~ "private_label"
    refute page.resp_body =~ "private_label"
    refute page.resp_body =~ ctx.tmp_dir
    refute page.resp_body =~ ctx.token
    refute inspect({Store.snapshot(), Store.details(id)}, limit: :infinity) =~ ctx.token
  end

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

  test "Pi JSONL passes only the answer to stdout and links counters to the pinned manifest", %{
    env: env,
    tmp_dir: dir
  } do
    cli = Path.expand("bin/agent-talk")
    {preview, 0} = System.cmd(cli, ~w(compose @plan), env: env)

    env =
      List.keystore(env, "AGENT_TALK_PIN", 0, {"AGENT_TALK_PIN", JSON.decode!(preview)["digest"]})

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
      ~S(printf 'private task' | "$1" --pi-json run p1 a1 t @plan -- sh -c 'cat >/dev/null; cat "$1"; exit 7' fixture "$2" 2>log)

    assert {"answer", 7} =
             System.cmd("bash", ["-c", script, "trial", cli, events], env: env, cd: dir)

    ["attempt", id] = File.read!(Path.join(dir, "log")) |> String.split()
    {out, 0} = System.cmd(cli, ["show", id], env: env)
    refute out =~ "private"
    refute out =~ "answer"

    assert %{
             "exit" => 7,
             "elapsed_ms" => elapsed,
             "pi" => %{"input" => 42, "messages" => 1, "complete" => true},
             "model_input" => "unknown",
             "manifest" =>
               %{"profile" => "plan", "config" => name, "components" => [_, _, stage]} = manifest
           } = JSON.decode!(out)

    assert is_integer(elapsed) and elapsed >= 0
    assert manifest["config_digest"] == Application.fetch_env!(:agent_talk, :catalog_digest)
    assert name == Prompts.config_name(manifest["config_digest"])
    assert manifest["renderer"] == "markdown-v1"
    assert Prompts.replay!("prompts", manifest).prompt =~ "# Create a plan"
    assert String.ends_with?(stage, "-plan.md")
    refute Store.finish(id, 0)
  end

  test "an interrupted attempt stays unknown; completion is single use" do
    id = Store.record(~w(p1 a1 t1), "track", "-")
    assert {_, [[_, _, _, _, _, nil, nil, nil]]} = Store.snapshot()
    assert %{elapsed_ms: nil} = Store.details(id)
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

  test "invalid requests and stale pins do not start a task", %{config: config, token: token} do
    req = %{"labels" => ~w(p1 a1 t1), "parts" => ["build/implement"], "pin" => ""}

    for invalid <- [
          req,
          Map.delete(req, "pin"),
          %{req | "parts" => [], "pin" => "unexpected"},
          %{req | "labels" => ["/path", "a", "t"]},
          %{req | "pin" => "old"},
          Map.put(req, "task_body", "text"),
          %{req | "parts" => ["unknown"]}
        ] do
      conn =
        Plug.Test.conn(:post, "http://127.0.0.1/start", JSON.encode!(invalid))
        |> Plug.Conn.put_req_header("content-type", "application/json")
        |> Plug.Conn.put_req_header("authorization", "Bearer " <> token)

      assert Web.call(conn, config).status == 400
    end

    assert Plug.Test.conn(:get, "http://invalid.test/")
           |> Web.call(config)
           |> Map.fetch!(:status) == 403

    assert {[], []} == Store.snapshot()
  end
end
