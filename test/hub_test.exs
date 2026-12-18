defmodule AgentTalk.HubTest do
  use ExUnit.Case
  alias AgentTalk.{Prompts, Store, Web}

  @moduletag :tmp_dir

  setup %{tmp_dir: dir} do
    {file, raw} = AgentTalk.TestConfig.create(dir)
    start_supervised!(AgentTalk.Runner.Group)
    start_supervised!({Store, ":memory:"})
    catalog = Prompts.load("prompts")
    start_supervised!({Task.Supervisor, name: AgentTalk.Workers})
    config = AgentTalk.Config.load!(catalog, file)

    cmd =
      "echo launch >> launches; /usr/bin/env > environment; /bin/cat > input; while [ -e hold ]; do /bin/sleep .02; done; exit 7"

    profile = %{
      "executable" => "/bin/sh",
      "args" => ["-c", cmd],
      "timeout_ms" => 5000,
      "env" => ["HOME"]
    }

    config = put_in(config.projects["p1"].profiles["a1"], profile)
    config = put_in(config.projects["p2"].profiles["a2"]["executable"], "/missing")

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

    for route <-
          ~w(compose start finish show review-code evidence assess cancel tasks/status tasks/preview tasks/run tasks/activate) do
      for headers <- [[], [{~c"authorization", ~c"Bearer wrong"}]] do
        assert post(ctx, route, headers, "{") == 401
      end
    end

    valid = %{labels: ~w(p1 a1 t1), request_id: "req"}
    body = JSON.encode!(valid)
    assert post(ctx, "start", [{~c"origin", ~c"https://example.test"} | auth], body) == 403

    for bad <- [
          "{",
          body <> body,
          body <> String.duplicate(" ", 500_000),
          String.replace(body, ~s("labels":), ~s("labels":[],"labels":))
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

  defp cli(ctx, args),
    do: System.cmd(Path.expand("bin/agent-talk"), args, env: ctx.env, stderr_to_stdout: true)

  defp request(ctx, req, route \\ "start") do
    conn =
      Plug.Test.conn(:post, "http://127.0.0.1/" <> route, JSON.encode!(req))
      |> Plug.Conn.put_req_header("content-type", "application/json")
      |> Plug.Conn.put_req_header("authorization", "Bearer " <> ctx.token)

    Web.call(conn, ctx.config)
  end

  defp wait(id, state, tries \\ 200) do
    row = Store.details(id)

    if row.state == state or tries == 0 do
      assert row.state == state
      row
    else
      Process.sleep(10)
      wait(id, state, tries - 1)
    end
  end

  test "CLI exits before the server child; another client sees exit 7 and can assess once", ctx do
    dir = ctx.config.projects["p1"].directory
    hold = Path.join(dir, "hold")
    File.touch!(hold)
    {out, 0} = cli(ctx, ~w(track p1 a1 private_label --request-id first))
    id = String.trim(out)
    assert %{exit: nil, elapsed_ms: nil} = wait(id, "running")

    for path <- ["/", "/runs?project=p1&state=running"] do
      page = Web.call(Plug.Test.conn(:get, "http://127.0.0.1" <> path), ctx.config)
      assert page.status == 200
      assert page.resp_body =~ "Running"
      refute page.resp_body =~ "private_label"
      refute page.resp_body =~ id
    end

    assert request(ctx, %{id: id, code: 0}, "finish").status == 400
    refute Store.assess(id, "verified")
    File.rm!(hold)
    wait(id, "finished")
    {json, 0} = cli(ctx, ["show", id])
    assert %{"exit" => 7, "state" => "finished", "outcome" => nil} = JSON.decode!(json)
    assert {"", 0} = cli(ctx, ["assess", id, "failed"])
    refute Store.assess(id, "verified")
    assert {[[_, _, _, _, 1, 1, 0, _, 1, 0]], _} = Store.snapshot()
    page = Web.call(Plug.Test.conn(:get, "http://127.0.0.1/"), ctx.config)

    for private <- [ctx.token, dir, "private_label"] do
      refute page.resp_body =~ private
      refute inspect(Store.snapshot()) =~ private
    end

    env = File.read!(Path.join(dir, "environment"))
    assert env =~ "HOME="
    refute env =~ "AGENT_TALK"
    refute env =~ ctx.token
  end

  @track %{labels: ~w(p1 a1 t), request_id: "first"}
  test "duplicate races and lost responses launch once, before and after restart", ctx do
    dir = ctx.config.projects["p1"].directory
    path = Path.join(ctx.tmp_dir, "history.sqlite3")
    stop_supervised!(Store)
    start_supervised!({Store, path})
    hold = Path.join(dir, "hold")
    File.touch!(hold)

    ids =
      1..12
      |> Task.async_stream(fn _ ->
        assert %{status: 202, resp_body: body} = request(ctx, @track)
        JSON.decode!(body)["id"]
      end)
      |> Enum.uniq()

    assert [ok: id] = ids
    assert request(ctx, %{@track | labels: ~w(p1 a1 changed)}).status == 409
    assert request(ctx, %{@track | request_id: "second"}).status == 409
    File.rm!(hold)
    result = wait(id, "finished")
    stop_supervised!(Store)
    start_supervised!({Store, path})
    assert result == Store.details(id)
    assert JSON.decode!(request(ctx, @track).resp_body) == %{"id" => id}
    assert File.read!(Path.join(dir, "launches")) == "launch\n"
  end

  test "pinned run delivers exact bytes and retains only public composition", ctx do
    {:ok, pack} = Prompts.compose(ctx.catalog, ["@plan"])
    req = Map.merge(@track, %{parts: ["@plan"], pin: pack.digest, input: "private example ✓"})

    for bad <- [
          %{req | pin: "stale"},
          %{req | parts: []},
          %{req | input: "  "},
          %{req | input: String.duplicate("x", 65537)},
          %{req | labels: ~w(unknown a1 t)},
          %{req | labels: ~w(p1 a2 t)}
        ] do
      assert request(ctx, bad).status == 400
    end

    assert {[], []} = Store.snapshot()

    for {input, key} <- [{req.input, "one"}, {"private example\r\n\n", "two"}] do
      assert %{status: 202, resp_body: body} =
               request(ctx, %{req | input: input, request_id: key})

      id = JSON.decode!(body)["id"]
      result = wait(id, "finished")
      assert Prompts.replay!("prompts", result.manifest).prompt == pack.prompt
      refute inspect(result) =~ "private example"

      assert File.read!(Path.join(ctx.tmp_dir, "p1/input")) ==
               pack.prompt <>
                 "\n# Task\n\n" <> input <> if(String.ends_with?(input, "\n"), do: "", else: "\n")
    end
  end

  defp accepted(ctx, req) do
    assert %{status: 202, resp_body: body} = request(ctx, req)
    JSON.decode!(body)["id"]
  end

  test "cancel and timeout stop the process group; stale cancels cannot affect the next attempt",
       ctx do
    dir = ctx.config.projects["p1"].directory
    script = "/bin/sleep 30 & echo $! > child; wait"
    ctx = put_in(ctx.config.projects["p1"].profiles["a1"]["args"], ["-c", script])
    id = accepted(ctx, @track)
    wait(id, "running")
    eventually(fn -> File.exists?(Path.join(dir, "child")) end)
    assert {"", 0} = cli(ctx, ["cancel", id])
    wait(id, "cancelled")
    refute Store.assess(id, "verified")
    child = File.read!(Path.join(dir, "child")) |> String.trim()
    assert {_, 1} = System.cmd("/bin/kill", ["-0", child], stderr_to_stdout: true)
    ctx = put_in(ctx.config.projects["p1"].profiles["a1"]["timeout_ms"], 120)
    second = accepted(ctx, %{@track | request_id: "timeout"})
    assert request(ctx, %{id: id}, "cancel").status == 400
    wait(second, "timed_out")
    assert id == accepted(ctx, @track)
  end

  test "worker crash and Store restart block new work until cleanup without relaunch", ctx do
    db = Path.join(ctx.tmp_dir, "crash.db")
    stop_supervised!(Store)
    start_supervised!({Store, db})
    dir = ctx.config.projects["p1"].directory
    # The leader and its child ignore TERM, leaving time to submit during cleanup.
    script = "trap '' TERM; /bin/sleep 15 & echo $! > child; wait"
    slow = put_in(ctx.config.projects["p1"].profiles["a1"]["args"], ["-c", script])
    marker = Path.join(dir, "child")

    for key <- ["crash", "restart"] do
      req = %{@track | request_id: key}
      next = %{@track | request_id: key <> "-next"}
      id = accepted(slow, req)
      wait(id, "running")
      eventually(fn -> File.exists?(marker) and File.read!(marker) != "" end)
      child = String.trim(File.read!(marker))
      File.rm!(marker)
      [pid] = Task.Supervisor.children(AgentTalk.Workers)
      ref = Process.monitor(pid)

      if key == "crash" do
        Process.exit(pid, :kill)
      else
        stop_supervised!(Store)
        start_supervised!({Store, db})
      end

      assert %{exit: nil} = wait(id, "interrupted")
      assert id == accepted(slow, req)
      assert {_, 0} = System.cmd("/bin/kill", ["-0", child], stderr_to_stdout: true)
      assert request(ctx, next).status == 409
      assert_receive {:DOWN, ^ref, _, _, _}, 3000

      eventually(fn ->
        match?({_, 1}, System.cmd("/bin/kill", ["-0", child], stderr_to_stdout: true))
      end)

      # A vanished child alone does not confirm that the group is empty.
      eventually(fn -> request(ctx, next).status == 202 end)
      assert %{exit: 7} = wait(accepted(ctx, next), "finished")
      assert id == accepted(slow, req)
    end
  end

  test "losing the group owner interrupts execution and leaves admission closed", ctx do
    dir = ctx.config.projects["p1"].directory
    marker = Path.join(dir, "leader")
    script = "echo $$ > leader; exec /bin/sleep 15"
    ctx = put_in(ctx.config.projects["p1"].profiles["a1"]["args"], ["-c", script])
    id = accepted(ctx, @track)
    wait(id, "running")
    eventually(fn -> File.exists?(marker) and File.read!(marker) != "" end)
    leader = String.trim(File.read!(marker))
    Process.exit(Process.whereis(AgentTalk.Runner.Group), :kill)
    assert %{exit: nil} = wait(id, "interrupted")

    eventually(fn ->
      match?({_, 1}, System.cmd("/bin/kill", ["-0", leader], stderr_to_stdout: true))
    end)

    assert id == accepted(ctx, @track)
    assert request(ctx, %{@track | request_id: "next"}).status == 409
  end

  defp eventually(check) do
    assert Enum.any?(1..150, fn _ ->
             Process.sleep(20)
             check.()
           end)
  end

  test "completion racing a cancel leaves one stable result", ctx do
    dir = ctx.config.projects["p1"].directory
    hold = Path.join(dir, "hold")
    File.touch!(hold)
    id = accepted(ctx, @track)
    wait(id, "running")
    release = Task.async(fn -> File.rm!(hold) end)
    assert request(ctx, %{id: id}, "cancel").status in [200, 400]
    Task.await(release)
    eventually(fn -> Store.details(id).state in ["finished", "cancelled"] end)
    result = Store.details(id)
    refute Store.cancel(id)
    assert id == accepted(ctx, @track)
    assert Store.details(id) == result
  end

  test "show distinguishes diagnostic hints from process status without retaining stderr", ctx do
    script = "printf 'private-secret: Invalid API key\\nrate limit' >&2; exit 0"
    ctx = put_in(ctx.config.projects["p1"].profiles["a1"]["args"], ["-c", script])
    id = accepted(ctx, @track)
    assert %{exit: 0, pi: nil} = wait(id, "finished")
    {body, 0} = cli(ctx, ["show", id])

    assert %{
             "diagnostics" => %{
               "complete" => true,
               "lines" => 2,
               "categories" => ["authentication_failed", "rate_limited"]
             }
           } = JSON.decode!(body)

    refute body =~ "private-secret"
  end

  test "Pi stdout is bounded and counted once; stderr, unknown tool names and answers stay private",
       ctx do
    dir = ctx.config.projects["p1"].directory
    exe = Path.join(dir, "fake")

    File.write!(exe, """
    #!/bin/sh
    echo "$@" > flags
    exec 0<&-
    /bin/dd if=/dev/zero bs=16384 count=6400 >&2 2>/dev/null
    /bin/dd if=/dev/zero bs=16384 count=70 2>/dev/null
    echo
    echo private-error >&2
    echo malformed
    echo '{"type":"turn_start"}'
    echo '{"type":"tool_execution_start","toolName":"read","toolCallId":"1","args":"private-path"}'
    echo '{"type":"tool_execution_end","toolCallId":"1","isError":true}'
    echo '{"type":"tool_execution_start","toolName":"private-tool","toolCallId":"2"}'
    echo '{"type":"tool_execution_end","toolCallId":"2","isError":false}'
    for i in 1 2; do
      printf '%s\\r\\n' '{"type":"message_end","message":{"role":"assistant","provider":"local","model":"fixture","usage":{"input":4,"output":2,"cacheRead":3,"cacheWrite":5,"cost":{"total":0.125}},"content":[{"type":"text","text":"private-answer ✓"}]}}'
    done
    echo '{"type":"agent_settled"}'
    printf partial
    exit 7
    """)

    File.chmod!(exe, 0o700)
    pi = %{"version" => "1", "provider" => "local", "model" => "fixture", "tools" => ["read"]}
    profile = %{"executable" => exe, "args" => [], "env" => [], "timeout_ms" => 5000, "pi" => pi}
    ctx = put_in(ctx.config.projects["p1"].profiles["a1"], profile)
    {:ok, pack} = Prompts.compose(ctx.catalog, ["@plan"])
    req = Map.merge(@track, %{parts: ["@plan"], pin: pack.digest, input: "private-prompt"})
    id = accepted(ctx, req)
    row = wait(id, "finished", 600)
    assert row.exit == 7
    assert %{"complete" => true, "bytes" => 104_857_614, "lines" => 1} = row.diagnostics

    assert %{
             "complete" => false,
             "discarded" => 3,
             "messages" => 1,
             "input" => 4,
             "output" => 2,
             "cacheRead" => 3,
             "cacheWrite" => 5,
             "cost" => 0.125,
             "tools" => 2,
             "errors" => 1,
             "version" => "1",
             "activity" => [
               %{"kind" => "turn"},
               %{"name" => "read", "error" => true},
               %{"name" => nil}
             ]
           } = row.pi

    refute JSON.encode!(row) =~ "private-"
    flags = File.read!(Path.join(dir, "flags"))
    assert flags =~ "--mode json --no-session"
    assert flags =~ "--no-context-files"
    assert flags =~ "--tools read"

    # Kill only the parser, then release a writer with more than a pipe buffer.
    hold = Path.join(dir, "hold")
    File.touch!(hold)
    script = File.read!(exe)

    File.write!(
      exe,
      String.replace(script, "exec 0<&-", "while [ -f hold ]; do /bin/sleep .02; done")
    )

    lost = accepted(ctx, %{req | request_id: "reader"})
    wait(lost, "running")
    [worker] = Task.Supervisor.children(AgentTalk.Workers)
    {:monitors, monitors} = Process.info(worker, :monitors)

    [reader] =
      for {:process, pid} <- monitors, :proc_lib.get_label(pid) == {:agent_talk, :stdout}, do: pid

    Process.exit(reader, :kill)
    File.rm!(hold)

    assert %{exit: 7, pi: %{"complete" => false}, diagnostics: %{"complete" => true}} =
             wait(lost, "finished", 600)

    assert request(ctx, %{@track | request_id: "missing"}).status == 400

    # Fail the optional summary write, not the terminal-state transaction.
    :ok =
      Exqlite.Sqlite3.execute(
        :sys.get_state(Store).db,
        "CREATE TRIGGER loss BEFORE UPDATE OF metrics ON details BEGIN SELECT RAISE(FAIL,'private-fault'); END"
      )

    log =
      ExUnit.CaptureLog.capture_log(fn ->
        next = accepted(ctx, %{req | request_id: "loss"})
        assert %{exit: 7, pi: %{"complete" => false}} = wait(next, "finished", 600)
      end)

    assert log =~ "Attempt metrics unavailable"
    refute log =~ "private-"
  end

  defmodule Collector do
    import Plug.Conn
    def init(opts), do: opts

    def call(conn, {owner, reply}) do
      {:ok, body, conn} = read_body(conn)
      send(owner, {:export, conn.method, conn.request_path, conn.req_headers, body})
      reply.(conn)
    end
  end

  defp collector(ctx, reply \\ &Plug.Conn.send_resp(&1, 200, "{}")) do
    server =
      start_supervised!(
        {Bandit,
         plug: {Collector, {self(), reply}}, ip: {127, 0, 0, 1}, port: 0, startup_log: false},
        id: Collector
      )

    {:ok, {_, port}} = ThousandIsland.listener_info(server)
    path = ctx.env |> List.keyfind("AGENT_TALK_CONFIG", 0) |> elem(1)
    raw = File.read!(path) |> JSON.decode!()
    File.write!(path, JSON.encode!(Map.put(raw, "otlp_port", port)))
    config = AgentTalk.Config.load!(ctx.catalog, path)
    stop_supervised!(Store)
    db = {Path.join(ctx.tmp_dir, "trace.db"), config.otlp_port}
    start_supervised!({Store, db})
    start_supervised!(AgentTalk.OTLP.supervisor())
    db
  end

  defp spans(ctx) do
    assert_receive {:export, "POST", "/v1/traces", headers, bytes}, 1500
    assert {"content-type", "application/json"} in headers

    for marker <- [ctx.token, "private", ctx.tmp_dir, "# Task", "AGENTS.md", "# Implement"] do
      refute bytes =~ marker
      refute inspect(headers) =~ marker
    end

    assert %{
             "resourceSpans" => [%{"resource" => resource, "scopeSpans" => [%{"spans" => spans}]}]
           } = JSON.decode!(bytes)

    assert fields(resource) == %{"service.name" => "agent-talk"}
    spans
  end

  defp fields(map) do
    Map.new(map["attributes"], fn %{"key" => key, "value" => value} ->
      [{_, v}] = Map.to_list(value)
      {key, v}
    end)
  end

  defp trace_fixture(ctx, tools, script) do
    exe = Path.join(ctx.config.projects["p1"].directory, "private-executable")
    File.write!(exe, script)
    File.chmod!(exe, 0o700)
    pi = %{"version" => "1", "provider" => "local", "model" => "fixture", "tools" => tools}
    profile = %{"executable" => exe, "args" => [], "env" => [], "timeout_ms" => 5000, "pi" => pi}
    ctx = put_in(ctx.config.projects["p1"].profiles["a1"], profile)
    {:ok, pack} = Prompts.compose(ctx.catalog, ["@plan"])

    req = %{
      request_id: "private-id",
      labels: ~w(p1 a1 private-task),
      parts: ["@plan"],
      pin: pack.digest,
      input: "private-prompt"
    }

    {ctx, req}
  end

  test "another CLI retrieves only approved Pi text after restart; expiry removes it", ctx do
    {ctx, req} =
      trace_fixture(ctx, [], """
      #!/bin/sh
      /bin/cat > input
      while [ -e hold ]; do /bin/sleep .02; done
      echo 'private-stderr' >&2
      echo '{"type":"message_end","message":{"role":"assistant","content":[{"type":"thinking","thinking":"private-reason"},{"type":"text","text":"private-answer ✓"}]}}'
      echo '{"type":"agent_settled"}'
      """)

    config = ctx.config
    {_, port} = collector(ctx)
    config = %{config | otlp_port: port}
    config = put_in(config.projects["p1"].profiles["a1"]["retain"], ~w(output evidence))
    config = put_in(config.projects["p1"].profiles["a1"]["retention_days"], 1)
    db = Path.join(ctx.tmp_dir, "attempts.db")
    stop_supervised!(Store)
    start_supervised!({Store, {db, config}})

    server =
      start_supervised!(
        {Bandit, plug: {Web, config}, ip: {127, 0, 0, 1}, port: 0, startup_log: false}
      )

    {:ok, {_, port}} = ThousandIsland.listener_info(server)
    env = List.keystore(ctx.env, "AGENT_TALK_PORT", 0, {"AGENT_TALK_PORT", to_string(port)})
    ctx = %{ctx | env: env, config: config}
    hold = Path.join(config.projects["p1"].directory, "hold")
    File.touch!(hold)
    {preview, 0} = cli(ctx, ~w(compose @plan))
    assert JSON.decode!(preview)["digest"] == req.pin
    assert {[], []} == Store.snapshot()

    {out, 0} =
      System.cmd(
        "/bin/sh",
        [
          "-c",
          ~s(printf private-prompt | "$1" run p1 a1 task @plan --pin "$2" --request-id retained),
          "fixture",
          Path.expand("bin/agent-talk"),
          req.pin
        ],
        env: env
      )

    id = String.trim(out)
    wait(id, "running")
    assert request(ctx, %{id: id, content: "early"}, "evidence").status == 400
    File.rm!(hold)
    wait(id, "finished")
    assert [_, _] = spans(ctx)
    stop_supervised!(Store)
    start_supervised!({Store, {db, config}})
    {body, 0} = cli(ctx, ["show", id])

    assert %{
             "output" => "available",
             "outcome" => nil,
             "artifacts" => %{"output" => %{"content" => "private-answer ✓"}}
           } = JSON.decode!(body)

    for marker <- ["private-reason", "private-stderr", "private-prompt", ctx.token, ctx.tmp_dir],
        do: refute(body =~ marker)

    out = JSON.decode!(body)["artifacts"]["output"]["reference"]
    upload = request(ctx, %{id: id, content: "private-evidence"}, "evidence")
    ref = JSON.decode!(upload.resp_body)["reference"]
    assert {"", 0} = cli(ctx, ["assess", id, "verified", "--output", out, "--evidence", ref])
    assert [review] = spans(ctx)
    refute inspect(review) =~ "local:"

    for path <- ["/", "/runs"] do
      page = Web.call(Plug.Test.conn(:get, "http://127.0.0.1" <> path), config)
      assert page.status == 200
      refute page.resp_body =~ "private-"
    end

    refute File.read!(db) =~ "private-"
    refute inspect(Store.snapshot()) =~ "private-"

    assert {:ok, {{_, 401, _}, _, _}} =
             :httpc.request(~c"http://127.0.0.1:#{port}/attempts/#{id}")

    path = Path.join(config.private_dir, "result-#{id}-output")
    assert File.read!(path) == "private-answer ✓"
    assert Bitwise.band(File.stat!(path).mode, 0o777) == 0o600
    File.write!(path, "private-forged ✓")
    assert Store.details(id).output == "incomplete"
    File.rm!(path)
    assert Store.details(id).output == "missing"
    File.write!(path, "private-answer ✓")
    File.chmod!(path, 0o600)
    denied = update_in(config.projects["p1"].profiles["a1"], &Map.delete(&1, "retain"))
    stop_supervised!(Store)
    start_supervised!({Store, {db, denied}})
    assert Store.details(id).output == "not_retained"
    :ok = Exqlite.Sqlite3.execute(:sys.get_state(Store).db, "UPDATE artifacts SET expires=0")
    stop_supervised!(Store)
    start_supervised!({Store, {db, config}})
    assert Store.details(id).output == "expired"
    refute File.exists?(path)
  end

  test "partial Pi replies are not available answers", ctx do
    {ctx, req} =
      trace_fixture(ctx, [], """
      #!/bin/sh
      /bin/cat >/dev/null
      /bin/cat reply
      """)

    config = ctx.config

    config =
      update_in(
        config.projects["p1"].profiles["a1"],
        &Map.merge(&1, %{"retain" => ["output"], "retention_days" => 1})
      )

    stop_supervised!(Store)
    start_supervised!({Store, {":memory:", config}})

    for reason <- ~w(stop aborted error length toolUse) do
      message = %{
        role: "assistant",
        stopReason: reason,
        content: [%{type: "text", text: "private-partial"}]
      }

      reply = JSON.encode!(%{type: "message_end", message: message}) <> "\n"
      settled = if reason == "stop", do: "", else: ~s({"type":"agent_settled"}\n)
      File.write!(Path.join(config.projects["p1"].directory, "reply"), reply <> settled)
      id = accepted(%{ctx | config: config}, %{req | request_id: reason})
      assert %{exit: 0, output: "incomplete"} = wait(id, "finished")
    end
  end

  test "retention isolates projects, drains large output and preserves exit on storage failure",
       ctx do
    config = ctx.config

    profile =
      Map.merge(config.projects["p1"].profiles["a1"], %{
        "args" => ["-c", "/bin/cat source; exit 7"],
        "retention_days" => 1,
        "retain" => ~w(output evidence)
      })

    config = put_in(config.projects["p1"].profiles["a1"], profile)
    config = put_in(config.projects["p2"].profiles["a2"], Map.drop(profile, ~w(retain)))
    stop_supervised!(Store)
    start_supervised!({Store, {":memory:", config}})
    ctx = %{ctx | config: config}
    db = :sys.get_state(Store).db

    run = fn project, name, bytes ->
      [id, agent] = project
      File.write!(Path.join(config.projects[id].directory, "source"), bytes)
      attempt = accepted(ctx, %{request_id: name, labels: [id, agent, "check"]})
      assert %{exit: 7} = row = wait(attempt, "finished")
      row
    end

    p = ~w(p1 a1)
    bytes = String.duplicate("✓", 21_845) <> "!"
    row = run.(p, "limit", bytes)
    assert row.artifacts["output"].content == bytes

    assert %{output: "not_retained", artifacts: artifacts} =
             other = run.(~w(p2 a2), "denied", bytes)

    assert artifacts == %{}
    assert request(ctx, %{id: other.trace_id, content: "private"}, "evidence").status == 400

    for {name, bad} <- [
          {"big", String.duplicate("a", 2_000_000)},
          {"binary", <<255>>},
          {"nul", <<0>>}
        ] do
      result = run.(p, name, bad)
      assert result.output == "incomplete"
      refute File.exists?(Path.join(config.private_dir, "result-#{result.trace_id}-output"))
    end

    id = row.trace_id

    for bad <- [" ", <<0>>, bytes <> "!"] do
      assert request(ctx, %{id: id, content: bad}, "evidence").status == 400
    end

    upload = %{id: id, content: "private-independent"}
    assert request(ctx, upload, "evidence").status == 200
    assert request(ctx, upload, "evidence").status == 400
    ref = Store.details(id).artifacts["evidence"].reference
    out = row.artifacts["output"].reference

    for bad <- [
          %{output: out},
          %{evidence: ref},
          %{output: nil, evidence: ref},
          %{output: out, evidence: "broken"},
          %{id: other.trace_id, output: out, evidence: ref}
        ] do
      assert request(ctx, Map.merge(%{id: id, outcome: "verified"}, bad), "assess").status == 400
    end

    assert Store.details(id).outcome == nil
    assert Store.assess(id, "verified", [out, AgentTalk.Prompts.hash("external-check")])

    :ok =
      Exqlite.Sqlite3.execute(
        db,
        "CREATE TRIGGER loss BEFORE UPDATE OF pin ON artifacts BEGIN SELECT RAISE(FAIL,'private-fault'); END"
      )

    lost = run.(p, "lost", "private-result")
    assert lost.output == "incomplete"
    failed_upload = %{upload | id: lost.trace_id}
    assert request(ctx, failed_upload, "evidence").status == 400
    assert Path.wildcard(Path.join(config.private_dir, "result-#{lost.trace_id}-*")) == []
    :ok = Exqlite.Sqlite3.execute(db, "DROP TRIGGER loss")
    assert request(ctx, failed_upload, "evidence").status == 200

    :ok =
      Exqlite.Sqlite3.execute(db, """
        WITH RECURSIVE n(i) AS (VALUES(1) UNION ALL SELECT i+1 FROM n WHERE i<1024)
        INSERT INTO artifacts(id,kind,expires) SELECT i,'output',unixepoch()+86400 FROM n
        LIMIT (SELECT 1024-count(*) FROM artifacts);
      """)

    full = run.(p, "full", "private-result")
    assert full.output == "incomplete"
    refute File.exists?(Path.join(config.private_dir, "result-#{full.trace_id}-output"))
    assert request(ctx, %{upload | id: full.trace_id}, "evidence").status == 400

    :ok = Exqlite.Sqlite3.execute(db, "UPDATE artifacts SET expires=0 WHERE id='#{id}'")
    send(Store, :purge)
    assert Store.details(id).output == "expired"
    refute File.exists?(Path.join(config.private_dir, "result-#{id}-output"))
    recovered = run.(p, "recovered", "new")
    assert recovered.output == "available"
    id = recovered.trace_id
    partial = Path.join(config.private_dir, "result-#{id}-evidence")
    File.write!(partial, "interrupted")
    assert Store.details(id).artifacts["evidence"] == recovered.artifacts["evidence"]
    assert Store.assess(id, "failed")
    assert request(ctx, %{upload | id: id}, "evidence").status == 400

    # A full batch of undeletable entries must not block later expired results.
    :ok =
      Exqlite.Sqlite3.execute(db, """
        UPDATE artifacts SET expires=0 WHERE length(id) <= 3 AND CAST(id AS INTEGER) <= 100;
        UPDATE artifacts SET expires=1 WHERE id='#{id}';
      """)

    send(Store, :purge)
    send(Store, :purge)
    assert Store.details(id).output == "expired"
    refute File.exists?(partial)
    refute File.exists?(Path.join(config.private_dir, "result-#{id}-output"))
  end

  test "both pipes drain while stdin is full, even if the diagnostic parser dies", ctx do
    {ctx, req} =
      trace_fixture(ctx, [], """
      #!/bin/sh
      while [ -e hold ]; do /bin/sleep .02; done
      (/bin/dd if=/dev/zero bs=16384 count=80 >&2 2>/dev/null; echo done > drained) &
      /bin/dd if=/dev/zero bs=16384 count=80 2>/dev/null
      echo
      /bin/cat > input
      wait
      echo '{"type":"turn_start"}'
      echo '{"type":"turn_end"}'
      exit 9
      """)

    dir = ctx.config.projects["p1"].directory
    hold = Path.join(dir, "hold")
    File.touch!(hold)
    input = String.duplicate("x", 65_536)
    id = accepted(ctx, %{req | input: input})
    wait(id, "running")
    [worker] = Task.Supervisor.children(AgentTalk.Workers)
    {:monitors, monitors} = Process.info(worker, :monitors)

    [reader] =
      for {:process, pid} <- monitors, :proc_lib.get_label(pid) == {:agent_talk, :stderr}, do: pid

    # The parser can hold one chunk. Its port owner must stop after one window.
    eventually(fn -> match?({:monitors, [{:process, _}]}, Process.info(reader, :monitors)) end)
    {:monitors, [{:process, source}]} = Process.info(reader, :monitors)
    :erlang.suspend_process(reader)
    File.rm!(hold)
    eventually(fn -> File.exists?(Path.join(dir, "input")) end)
    Process.sleep(100)
    refute File.exists?(Path.join(dir, "drained"))
    assert {:message_queue_len, n} = Process.info(reader, :message_queue_len)
    assert n <= 1
    assert {:message_queue_len, queued} = Process.info(source, :message_queue_len)
    assert queued in 1..8
    Process.exit(reader, :kill)

    assert %{
             exit: 9,
             pi: %{"activity" => [%{"kind" => "turn"}], "discarded" => 1},
             diagnostics: %{"complete" => false}
           } = wait(id, "finished")

    assert String.ends_with?(File.read!(Path.join(dir, "input")), input <> "\n")
  end

  test "OTLP links sanitized attempt, aggregate usage, observed calls and later assessment",
       ctx do
    db = collector(ctx)

    {ctx, req} =
      trace_fixture(ctx, ["read"], """
      #!/bin/sh
      echo private-stderr >&2
      echo '{"type":"turn_start"}'
      echo '{"type":"tool_execution_start","toolCallId":"private-id","toolName":"read","args":"private-path"}'
      /bin/sleep .1
      echo '{"type":"tool_execution_end","toolCallId":"private-id","result":"private-result","isError":true}'
      echo '{"type":"message_end","message":{"role":"assistant","model":"fixture","provider":"local","usage":{"input":4,"output":2,"cacheRead":3,"cacheWrite":5,"cost":{"total":0.125}},"content":[{"type":"text","text":"private-answer"},{"type":"thinking","thinking":"private-reason"}]}}'
      echo '{"type":"turn_end"}'
      echo '{"type":"agent_settled"}'
      exit 7
      """)

    id = accepted(ctx, req)
    assert %{trace_id: ^id, exit: 7, pi: %{"complete" => true}} = wait(id, "finished")
    [attempt, agent, turn, tool] = spans(ctx)

    for span <- [attempt, agent, turn, tool] do
      assert span["traceId"] == id
      assert span["spanId"] =~ ~r/^[0-9a-f]{16}$/

      assert String.to_integer(span["endTimeUnixNano"]) >=
               String.to_integer(span["startTimeUnixNano"])
    end

    assert agent["parentSpanId"] == attempt["spanId"]
    assert turn["parentSpanId"] == agent["spanId"]
    assert tool["parentSpanId"] == agent["spanId"]

    assert String.to_integer(tool["endTimeUnixNano"]) -
             String.to_integer(tool["startTimeUnixNano"]) >= 25_000_000

    assert attempt["status"]["code"] == 2
    assert agent["status"]["code"] == 2
    assert fields(agent)["gen_ai.agent.version"] == "1"
    assert fields(attempt)["agent_talk.prompt.digest"] == req.pin

    assert %{
             "agent_talk.exit_code" => "7",
             "error.type" => "nonzero_exit",
             "agent_talk.complete" => true
           } = fields(attempt)

    assert %{
             "gen_ai.operation.name" => "invoke_agent",
             "gen_ai.provider.name" => "local",
             "gen_ai.response.model" => "fixture",
             "gen_ai.usage.input_tokens" => "12",
             "gen_ai.usage.output_tokens" => "2",
             "gen_ai.usage.cache_read.input_tokens" => "3",
             "gen_ai.usage.cache_creation.input_tokens" => "5",
             "agent_talk.cost" => 0.125,
             "agent_talk.currency" => "USD"
           } = fields(agent)

    assert %{
             "gen_ai.operation.name" => "execute_tool",
             "gen_ai.tool.name" => "read",
             "error.type" => "tool_error"
           } = fields(tool)

    refute Map.has_key?(fields(turn), "gen_ai.usage.input_tokens")
    stop_supervised!(Store)
    start_supervised!({Store, db})
    assert {body, 0} = cli(ctx, ["show", id])
    assert %{"trace_id" => ^id, "exit" => 7} = JSON.decode!(body)
    assert {"", 0} = cli(ctx, ["assess", id, "failed"])
    [review] = spans(ctx)
    assert review["traceId"] == id
    assert review["parentSpanId"] == attempt["spanId"]
    assert [event] = review["events"]
    assert %{"agent_talk.attempt.id" => ^id, "agent_talk.outcome" => "failed"} = fields(event)
    refute Store.assess(id, "verified")
    assert id == accepted(ctx, req)
    refute_receive {:export, _, _, _, _}

    assert %{status: 200, resp_body: html} =
             Web.call(Plug.Test.conn(:get, "http://127.0.0.1/"), ctx.config)

    refute html =~ "private"
    refute html =~ ctx.token
  end

  defp export(port, id, result) do
    {:ok, pid} = AgentTalk.OTLP.export(port, id, result)
    ref = Process.monitor(pid)
    assert_receive {:DOWN, ^ref, :process, ^pid, _}, 2500
  end

  test "a lost reply, redirect and 503 do not replay a trace POST", ctx do
    counter = :atomics.new(1, [])

    {_, port} =
      collector(ctx, fn conn ->
        import Plug.Conn

        case :atomics.add_get(counter, 1, 1) do
          2 ->
            Process.exit(self(), :kill)

          3 ->
            conn
            |> put_resp_header("location", "http://127.0.0.1:#{conn.port}/other")
            |> send_resp(307, "")

          4 ->
            conn |> put_resp_header("retry-after", "1") |> send_resp(503, "")

          _ ->
            send_resp(conn, 200, "{}")
        end
      end)

    for i <- 1..4 do
      id = String.duplicate(to_string(i), 32)
      export(port, id, {:assessment, "failed"})
      assert [%{"traceId" => ^id}] = spans(ctx)
      assert :atomics.get(counter, 1) == i
    end
  end

  test "saturated, disconnected or absent exporter never blocks work or repeats a launch", ctx do
    collector(ctx)
    dir = ctx.config.projects["p1"].directory
    id = accepted(ctx, @track)
    assert %{exit: 7} = wait(id, "finished")
    [attempt] = spans(ctx)
    refute Map.has_key?(fields(attempt), "agent_talk.prompt.digest")
    eventually(fn -> Task.Supervisor.children(AgentTalk.OTLP) == [] end)

    slots =
      for _ <- 1..2 do
        {:ok, pid} =
          Task.Supervisor.start_child(AgentTalk.OTLP, fn ->
            receive do
              :release -> :ok
            end
          end)

        pid
      end

    second = accepted(ctx, %{@track | request_id: "second"})
    assert %{exit: 7} = wait(second, "finished")
    assert {body, 0} = cli(ctx, ["show", second])
    assert %{"exit" => 7} = JSON.decode!(body)
    for pid <- slots, do: send(pid, :release)
    eventually(fn -> Task.Supervisor.children(AgentTalk.OTLP) == [] end)
    assert Store.assess(id, "failed")
    assert [%{"name" => "agent_talk.assessment", "traceId" => ^id}] = spans(ctx)
    refute_receive {:export, _, _, _, _}
    stop_supervised!(Collector)

    for key <- ["offline", "absent"] do
      if key == "absent", do: stop_supervised!(AgentTalk.OTLP)
      req = %{@track | request_id: key}
      next = accepted(ctx, req)
      assert %{exit: 7} = wait(next, "finished")
      assert next == accepted(ctx, req)
      assert {"", 0} = cli(ctx, ["assess", next, "failed"])
      assert {body, 0} = cli(ctx, ["show", next])
      assert %{"trace_id" => ^next, "outcome" => "failed", "exit" => 7} = JSON.decode!(body)
    end

    assert File.read!(Path.join(dir, "launches")) == String.duplicate("launch\n", 4)
  end

  test "OTLP costs are doubles, and token counts fit signed int64", ctx do
    {_, port} = collector(ctx)
    max = 9_223_372_036_854_775_807

    for {cost, expected} <- [{0, 0.0}, {2, 2.0}, {0.125, 0.125}] do
      msg = %{role: "assistant", usage: %{cost: %{total: cost}}}
      event = JSON.encode!(%{type: "message_end", message: msg}) <> "\n"
      {metrics, _} = AgentTalk.Pi.read([event], %{"tools" => []})
      metrics = %{metrics | "input" => max, "cacheRead" => 1, "cacheWrite" => 0, "output" => max}
      result = {:attempt, [0, 1, "plan", "-"], 1, "finished", 0, metrics}
      export(port, String.duplicate("a", 32), result)
      [attempt, agent] = spans(ctx)
      refute Map.has_key?(fields(attempt), "agent_talk.cost")
      attrs = Map.new(agent["attributes"], &{&1["key"], &1["value"]})
      assert attrs["agent_talk.cost"] === %{"doubleValue" => expected}
      assert attrs["agent_talk.currency"] == %{"stringValue" => "USD"}
      assert attrs["gen_ai.usage.output_tokens"] == %{"intValue" => to_string(max)}
      refute Map.has_key?(attrs, "gen_ai.usage.input_tokens")
    end
  end

  test "missing usage and unapproved Pi identifiers stay out of traces and logs", ctx do
    collector(ctx)

    {ctx, req} =
      trace_fixture(ctx, [], """
      #!/bin/sh
      echo 'private-malformed'
      echo '{"type":"tool_execution_start","toolName":"private-tool","toolCallId":"private-id"}'
      echo '{"type":"tool_execution_end","toolCallId":"private-id","isError":false}'
      echo '{"type":"message_end","message":{"role":"assistant","model":"private-model","provider":"private-provider","stopReason":"error","errorMessage":"private-failure"}}'
      echo '{"type":"agent_settled"}'
      exit 0
      """)

    log =
      ExUnit.CaptureLog.capture_log(fn ->
        id = accepted(ctx, req)
        assert %{exit: 0} = wait(id, "finished")
        [attempt, agent, tool] = spans(ctx)
        assert fields(attempt)["agent_talk.complete"] == false
        assert attempt["status"]["code"] == 0

        for key <-
              ~w(gen_ai.usage.input_tokens gen_ai.usage.output_tokens gen_ai.provider.name gen_ai.response.model agent_talk.cost agent_talk.currency) do
          refute Map.has_key?(fields(agent), key)
        end

        refute Map.has_key?(fields(tool), "gen_ai.tool.name")
      end)

    refute log =~ "private"
    refute log =~ ctx.token
  end

  test "launch failure is terminal", ctx do
    {id, 0} = cli(ctx, ~w(track p2 a2 test --request-id missing))
    assert %{exit: nil} = wait(String.trim(id), "launch_failed")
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
end
