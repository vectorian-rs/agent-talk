defmodule AgentTalk.TaskControlsTest do
  use ExUnit.Case
  import Plug.Conn
  alias AgentTalk.{Browser, Checkout, Config, Execution, Prompts, Store, TaskControls, Web}
  @moduletag :tmp_dir
  @cli Path.expand("bin/agent-talk")
  @task "/projects/p1/tasks/B1"
  @next "/projects/p1/tasks/B2"
  @actions [:task_preview, :submit, :attempt_read, :cancel]

  setup %{tmp_dir: dir} do
    {file, raw} = AgentTalk.TestConfig.create(dir)
    root = raw["projects"]["p1"]["directory"]
    for id <- ~w(p1 p2), do: git(raw["projects"][id]["directory"], ~w(init -q))
    File.mkdir_p!(Path.join(root, ".agent-talk/tasks"))
    File.mkdir_p!(Path.join(root, ".agent-talk/specs"))
    File.write!(Path.join(root, "agent-talk.toml"), ~s(project_id = "p1"))
    File.write!(Path.join(root, ".agent-talk/specs/s.md"), "private-spec")
    task = File.read!("examples/auth/AUTH-1.json") |> JSON.decode!()
    policy = %{"target" => "api", "harness" => "test", "model" => "local", "tools" => []}

    for {id, deps} <- [{"B1", []}, {"B2", ["B1"]}] do
      definition =
        task
        |> Map.merge(policy)
        |> Map.merge(%{"id" => id, "depends_on" => deps})
        |> put_in(["task_description", "objective"], "private-objective")

      File.write!(Path.join(root, ".agent-talk/tasks/#{id}.json"), JSON.encode!(definition))
    end

    git(root, ~w(add .))

    git(
      root,
      ~w(-c user.name=test -c user.email=test@example.test -c commit.gpgsign=false commit -qm fixture)
    )

    commit = git(root, ~w(rev-parse HEAD))

    script = """
    trap '' TERM
    /bin/cat >/dev/null
    echo launch >> "$1/launches"
    echo 'permission denied private-stderr' >&2
    while test -f "$1/wait"; do /bin/sleep 0.05; done
    echo private-change > result
    """

    profile = %{
      "executable" => "/bin/sh",
      "args" => ["-c", script, "fixture", dir],
      "timeout_ms" => 15000,
      "task" => Map.put(policy, "version", "1"),
      "retain" => ~w(task stdin changes evidence),
      "change_paths" => ["result"],
      "retention_days" => 1
    }

    raw =
      raw
      |> put_in(["projects", "p1", "local_browsing"], true)
      |> put_in(["projects", "p1", "plan"], %{
        "commit" => commit,
        "spec" => "s",
        "tasks" => ~w(B1 B2)
      })
      |> put_in(["projects", "p1", "profiles", "planned"], profile)

    File.write!(file, JSON.encode!(raw))
    config = Config.load!(Prompts.load("prompts"), file)
    start_supervised!(AgentTalk.Runner.Group)
    start_supervised!({Task.Supervisor, name: AgentTalk.Workers})
    start_supervised!({Store, {Path.join(dir, "db"), config}})
    {:ok, plan} = Checkout.review("p1", config.projects["p1"], config.catalog)
    {:ok, _} = Store.activate("p1", plan)
    {config, preview} = approve(config, "B1")

    server =
      start_supervised!(
        {Bandit, plug: {Web, config}, ip: {127, 0, 0, 1}, port: 0, startup_log: false}
      )

    {:ok, {_, port}} = ThousandIsland.listener_info(server)
    env = [{"AGENT_TALK_PORT", to_string(port)}, {"AGENT_TALK_CONFIG", file}]

    %{
      config: config,
      preview: preview,
      env: env,
      root: root,
      session: grants(@actions),
      wait: Path.join(dir, "wait"),
      launches: Path.join(dir, "launches")
    }
  end

  defp git(dir, args) do
    {out, 0} = System.cmd("git", args, cd: dir)
    String.trim(out)
  end

  defp approve(config, task) do
    {:ok, p} = Execution.preview(config, "p1", config.projects["p1"], Store.plan("p1"), task)
    {put_in(config.projects["p1"].approvals[task], %{"id" => "owner", "pin" => p.task_pin}), p}
  end

  defp cli(ctx, args) do
    {out, 0} = System.cmd(@cli, args, env: ctx.env, cd: ctx.root)
    String.trim(out)
  end

  defp grants(actions, other \\ []) do
    pairs = for {id, list} <- [{"p1", actions}, {"p2", other}], action <- list, do: {id, action}
    %{grants: MapSet.new(pairs), expires: System.monotonic_time(:second) + 60}
  end

  defp request(ctx, path, form \\ nil, opts \\ []) do
    conn =
      Plug.Test.conn(
        if(form, do: :post, else: :get),
        "http://127.0.0.1" <> path,
        if(form, do: URI.encode_query(form))
      )
      |> put_req_header("cookie", Keyword.get(opts, :cookie, "agent_talk_project=key"))

    conn =
      if form do
        conn
        |> put_req_header("content-type", "application/x-www-form-urlencoded")
        |> put_req_header(
          "origin",
          Keyword.get(opts, :origin, "http://127.0.0.1:#{get_sock_data(conn).port}")
        )
      else
        conn
      end

    TaskControls.call(conn, ctx.config, fn
      "key" -> ctx.session
      _ -> nil
    end)
  end

  defp page(ctx, path) do
    assert %{status: 200, resp_body: body} = request(ctx, path)
    body
  end

  defp fields(body),
    do: Map.new(Regex.scan(~r/name="(\w+)" value="([^"]+)"/, body), fn [_, k, v] -> {k, v} end)

  defp run(ctx, form) do
    response = request(ctx, @task, form)
    assert response.status == 303
    [path] = get_resp_header(response, "location")
    path
  end

  defp eventually(check, tries \\ 300)
  defp eventually(check, 0), do: assert(check.())

  defp eventually(check, n) do
    unless check.() do
      Process.sleep(20)
      eventually(check, n - 1)
    end
  end

  defp assert_private_fields_absent(ctx, body) do
    for marker <- [
          "private-",
          ctx.root,
          ctx.preview.prompt,
          ctx.preview.stdin,
          String.duplicate("deadbeef", 8),
          "/bin/sh"
        ] do
      refute body =~ marker
    end
  end

  test "allowlisted preview is inert and stale source, approval or pins prevent admission", ctx do
    body = page(ctx, @task)
    assert_private_fields_absent(ctx, body)

    for value <- [
          ctx.preview.revision,
          ctx.preview.commit,
          ctx.preview.prompt_pin,
          ctx.preview.task_pin,
          "planned",
          "api",
          "Permitted tools" | ctx.preview.manifest["components"]
        ],
        do: assert(body =~ value)

    form = fields(body)
    blocked = page(ctx, @next)
    assert blocked =~ "No verified selection"
    assert blocked =~ "planned"
    assert blocked =~ "Pending input bindings"
    refute blocked =~ "Run task"
    unapproved = put_in(ctx.config.projects["p1"].approvals, %{})
    assert page(unapproved, @task) =~ "Owner approval required"
    refute page(unapproved, @task) =~ "Run task"
    assert request(unapproved, @task, form).status == 409

    git(
      ctx.root,
      ~w(-c user.name=test -c user.email=test@example.test -c commit.gpgsign=false commit --allow-empty -qm replacement)
    )

    stale = put_in(ctx.config.projects["p1"].plan["commit"], git(ctx.root, ~w(rev-parse HEAD)))
    assert request(stale, @task, form).status == 409

    for pin <- [ctx.preview.task_pin, ctx.preview.prompt_pin] do
      changed = String.replace(form["pins"], pin, String.duplicate("0", 64))
      assert request(ctx, @task, %{form | "pins" => changed}).status == 409
    end

    {:ok, replacement} = Checkout.review("p1", stale.config.projects["p1"], stale.config.catalog)
    {:ok, _} = Store.activate("p1", replacement)
    assert request(stale, @task, form).status == 409
    assert Store.snapshot() == {[], []}
  end

  test "loopback browsing and review confer no grants; recheck exact project pairs on POST",
       ctx do
    form = fields(page(ctx, @task))
    {:ok, key} = Store.review(Store.review_code(), :login)

    for cookie <- ["", "agent_talk_review=" <> key] do
      assert request(ctx, @task, nil, cookie: cookie).status == 404
      assert request(ctx, @task, form, cookie: cookie).status == 404
    end

    assert request(ctx, @task, form, origin: "http://other").status == 403
    assert request(ctx, @task, %{form | "csrf" => "bad"}).status == 403
    assert request(ctx, @next, form).status == 403
    assert request(ctx, @task, Map.put(form, "command", "anything")).status == 400
    assert request(ctx, @task <> "?x", form).status == 403

    for session <- [
          nil,
          %{ctx.session | expires: System.monotonic_time(:second)},
          grants([:submit]),
          grants([:task_preview], [:submit])
        ] do
      assert request(%{ctx | session: session}, @task, form).status == 404
    end

    refute page(%{ctx | session: grants([:task_preview], [:submit])}, @task) =~ "Run task"

    assert request(ctx, "/projects/p2/tasks/B1").resp_body ==
             request(ctx, "/projects/unknown/tasks/B1").resp_body

    assert request(update_in(ctx.config.projects, &Map.delete(&1, "p1")), @task, form).status ==
             404

    conn =
      Plug.Test.conn(:get, "http://127.0.0.1" <> @task)
      |> put_req_header("cookie", "agent_talk_project=key")

    assert Web.call(conn, ctx.config).status == 404

    assert TaskControls.call(%{conn | host: "other"}, ctx.config, fn _ -> ctx.session end).status ==
             403

    assert Store.snapshot() == {[], []}
  end

  test "same form and CLI recover one launch; receipt, refresh and independent assessment", ctx do
    limited = %{ctx | session: grants([:task_preview, :submit])}
    form = fields(page(limited, @task))
    receipt = request(limited, @task, form)
    assert receipt.status == 200
    assert receipt.resp_body =~ "Request accepted"
    path = run(ctx, form)
    id = Path.basename(path)
    refute receipt.resp_body =~ id
    assert run(ctx, form) == path

    assert cli(ctx, [
             "run-task",
             "B1",
             "--prompt-pin",
             ctx.preview.prompt_pin,
             "--task-pin",
             ctx.preview.task_pin,
             "--request-id",
             form["request_id"]
           ]) == id

    eventually(fn -> Store.details(id).state == "finished" end)

    assert request(ctx, @task, %{
             form
             | "pins" => String.duplicate("0", 64) <> ":" <> ctx.preview.prompt_pin
           }).status == 409

    body = page(ctx, path)
    assert body == page(ctx, path)
    assert_private_fields_absent(ctx, body)

    for value <- [
          "Execution completed",
          "Execution succeeded",
          "Exit: 0",
          "Unassessed",
          "permission_denied",
          "Ended:",
          id
        ],
        do: assert(body =~ value)

    assert JSON.decode!(cli(ctx, ["show", id]))["outcome"] == nil
    assert Store.assess(id, "verified", [Prompts.hash("output"), Prompts.hash("evidence")])
    assert page(ctx, path) =~ "Independently verified"
    assert run(ctx, form) == path
    assert File.read!(ctx.launches) == "launch\n"
  end

  test "only a matching active planned attempt can be stopped; cleanup holds the slot", ctx do
    File.touch!(ctx.wait)
    form = fields(page(ctx, @task))
    next = fields(page(ctx, @task))
    path = run(ctx, form)
    id = Path.basename(path)
    eventually(fn -> File.exists?(ctx.launches) end)
    assert run(ctx, form) == path
    assert page(ctx, @task) =~ "capacity unavailable"
    cancel = fields(page(ctx, path))
    assert cancel["cancel"] == "1"
    refute page(%{ctx | session: grants([:attempt_read])}, path) =~ "Request cancellation"

    for session <- [
          nil,
          %{ctx.session | expires: System.monotonic_time(:second)},
          grants([:cancel]),
          grants([:attempt_read], [:cancel])
        ] do
      assert request(%{ctx | session: session}, path, cancel).status == 404
    end

    assert request(ctx, path, nil, cookie: "agent_talk_review=key").status == 404
    assert request(ctx, path, cancel, cookie: "agent_talk_review=key").status == 404
    assert request(ctx, path, %{cancel | "csrf" => "bad"}).status == 403
    other = "/projects/p2/attempts/" <> id
    both = %{ctx | session: grants(@actions, @actions)}
    assert request(both, other).status == 404
    assert request(both, other, %{cancel | "csrf" => Browser.csrf("key", other)}).status == 404
    assert Store.details(id).state == "running"
    assert request(ctx, path, cancel).status == 303
    assert request(ctx, path, cancel).status == 303
    assert request(ctx, @task, next).status == 409
    eventually(fn -> Store.details(id).state == "cancelled" end)
    assert JSON.decode!(cli(ctx, ["show", id]))["state"] == "cancelled"
    refute page(ctx, path) =~ "Request cancellation"

    replacement = run(ctx, next)
    assert replacement != path
    eventually(fn -> File.read!(ctx.launches) == "launch\nlaunch\n" end)
    assert request(ctx, path, cancel).status == 303
    File.rm!(ctx.wait)
    eventually(fn -> Store.details(Path.basename(replacement)).state == "finished" end)
    assert page(ctx, replacement) =~ "Execution succeeded"
  end

  test "completion racing a cancellation leaves one stable result", ctx do
    File.touch!(ctx.wait)
    path = run(ctx, fields(page(ctx, @task)))
    id = Path.basename(path)
    eventually(fn -> File.exists?(ctx.launches) end)
    cancel = fields(page(ctx, path))
    release = Task.async(fn -> File.rm!(ctx.wait) end)
    assert request(ctx, path, cancel).status == 303
    Task.await(release)
    eventually(fn -> Store.details(id).state in ~w(finished cancelled) end)
    result = page(ctx, path)
    assert request(ctx, path, cancel).status == 303
    assert page(ctx, path) == result
    assert File.read!(ctx.launches) == "launch\n"
  end

  test "a CLI track attempt in the same project is outside both controls", ctx do
    id = cli(ctx, ~w(track p1 a1 B1 --request-id plain))
    path = "/projects/p1/attempts/" <> id
    assert request(ctx, path).status == 404

    assert request(ctx, path, %{"csrf" => Browser.csrf("key", path), "cancel" => "1"}).status ==
             404

    eventually(fn -> Store.details(id).state == "finished" end)
  end

  test "a verified binding is checked again for missing or expired evidence", ctx do
    id = run(ctx, fields(page(ctx, @task))) |> Path.basename()
    eventually(fn -> Store.details(id).state == "finished" end)
    output = Store.details(id).artifacts["changes"].reference
    {:ok, %{reference: evidence}} = Store.evidence(id, "private-checks")
    assert Store.assess(id, "verified", [output, evidence])
    config = put_in(ctx.config, [:projects, "p1", :bindings, "B2"], %{"B1" => id})
    {config, _} = approve(config, "B2")
    bound = %{ctx | config: config}
    body = page(bound, @next)
    assert body =~ id
    assert body =~ "Verified"
    assert_private_fields_absent(ctx, body)
    form = fields(body)
    assert request(ctx, @next, form).status == 409
    db = :sys.get_state(Store).db

    for update <- ["expires=0", "expires=9999999999, pin=NULL"] do
      :ok = Exqlite.Sqlite3.execute(db, "UPDATE artifacts SET #{update} WHERE kind='evidence'")
      assert page(bound, @next) =~ "unavailable or expired"
      assert request(bound, @next, form).status == 409
      assert List.last(Store.plan("p1")["tasks"])["attempts"] == []
    end
  end
end
