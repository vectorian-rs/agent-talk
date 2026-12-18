defmodule AgentTalk.HubTest do
  use ExUnit.Case
  alias AgentTalk.{Prompts, Store, Web}

  @moduletag :tmp_dir

  setup %{tmp_dir: dir} do
    {file, raw} = AgentTalk.TestConfig.create(dir)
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

    for route <- ~w(compose start finish show assess) do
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
