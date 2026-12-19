defmodule AgentTalk.PlanningTest do
  use ExUnit.Case
  alias AgentTalk.{Config, Planning, Prompts, Store, TaskDefinition, Web}
  @moduletag :tmp_dir
  @path "/projects/p1/plan"
  @cli Path.expand("bin/agent-talk")

  setup %{tmp_dir: dir} do
    {file, raw} = AgentTalk.TestConfig.create(dir)
    root = raw["projects"]["p1"]["directory"]
    git(root, ~w(init -q))
    File.write!(Path.join(root, "agent-talk.toml"), ~s(project_id = "p1"\n))
    File.write!(Path.join(root, "account.ex"), "fixture")
    source = commit(root)
    catalog = Prompts.load("prompts")
    config = Config.load!(catalog, file)

    auth = %{
      access: :draft_author,
      project_id: "p1",
      project: config.projects["p1"],
      catalog: catalog,
      csrf: "test-token"
    }

    %{
      auth: auth,
      root: root,
      source: source,
      raw: raw,
      config_file: file,
      config: config,
      form: form(source)
    }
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

  defp form(source) do
    task = %{
      "id" => "A",
      "covers" => "R1",
      "objective" => "Protect account",
      "context" => "account.ex",
      "inputs" => "Session cookie",
      "output" => "Patch and tests",
      "constraints" => "Reuse the store",
      "simplify" => "Remove duplicate reads",
      "retest" => "Run focused tests; expect 200",
      "check" => "Verify only own data",
      "target" => "api",
      "prompts" => "build/01af86549eb8-implement-backend.md base/8843e07b0273-ponytail.md",
      "model" => "local",
      "harness" => "test",
      "tools" => "",
      "depends_on" => ""
    }

    %{
      "source" => source,
      "csrf" => "test-token",
      "spec" => %{
        "spec" => "account",
        "request" => "Protect accounts",
        "behavior" => "Only owners see their account",
        "constraints" => "No new service",
        "findings" => "account.ex reads sessions",
        "decisions" => "Reuse the store",
        "verification" => "Exercise valid and expired cookies",
        "questions" => ""
      },
      "scenarios" => %{
        "1" => %{
          "id" => "R1",
          "must" => "show own account",
          "when" => "signed in",
          "then" => "return 200"
        },
        "2" => %{
          "id" => "R2",
          "must" => "NOT expose data",
          "when" => "signed out",
          "then" => "refuse access"
        }
      },
      "tasks" => %{
        "1" => task,
        "2" => %{
          task
          | "id" => "B",
            "covers" => "R2",
            "depends_on" => "A",
            "objective" => "Test refusal",
            "check" => "Verify no data on refusal"
        }
      }
    }
  end

  defp post(auth, form, action \\ "validate") do
    body = Map.put(form, "action", action) |> Plug.Conn.Query.encode() |> Plug.Conn.Query.decode()
    Plug.Test.conn(:post, @path, body) |> Planning.call(auth)
  end

  test "coverage follows task order and matches whole scenario IDs" do
    scenarios = for id <- ~w(R1 R10 R2), do: %{"id" => id}
    tasks = [%{"id" => "B", "covers" => "R10 R2"}, %{"id" => "A", "covers" => "R2"}]

    assert Planning.Draft.coverage(scenarios, tasks) == [
             {"R1", []},
             {"R10", ["B"]},
             {"R2", ["B", "A"]}
           ]
  end

  test "reading a project does not authorize planning or export", %{auth: auth, form: form} do
    for access <- [:project_read, :review, nil] do
      reader = %{auth | access: access}
      assert Planning.call(Plug.Test.conn(:get, @path), reader).status == 403

      for action <- ~w(tasks:add validate export),
          do: assert(post(reader, form, action).status == 403)
    end

    assert post(%{auth | project_id: "p2"}, form, "export").status == 403
    assert post(auth, Map.put(form, "project_id", "p2")).status == 400
  end

  test "start with a request, refine, add a refusal and order dependent tasks", ctx do
    %{auth: auth, form: form} = ctx
    assert auth.project.plan == nil
    page = Planning.call(Plug.Test.conn(:get, @path), auth)
    assert page.status == 200
    assert page.resp_body =~ ctx.source
    assert page.resp_body =~ ~s(name="csrf" value="test-token")
    assert Plug.Conn.get_resp_header(page, "cache-control") == ["private, no-store"]

    first =
      form |> Map.drop(~w(scenarios tasks)) |> put_in(["spec", "behavior"], "Initial requirement")

    added = post(auth, first, "scenarios:add").resp_body
    assert added =~ "Initial requirement"
    assert added =~ "scenarios[1][must]"
    refined = update_in(form["scenarios"], &Map.delete(&1, "2"))
    assert post(auth, refined, "scenarios:add").resp_body =~ "Only owners see their account"
    assert post(auth, form, "tasks:add").resp_body =~ "tasks[3][inputs]"
    assert post(auth, form, "tasks:up:2").resp_body =~ ~s([&quot;B&quot;,&quot;A&quot;])
    assert post(auth, form, "tasks:remove:2").resp_body =~ "R2: Missing coverage"
    page = post(auth, form)
    assert page.status == 200

    for text <- [
          "Structure valid. Not approved",
          "R1: A",
          "R2: B",
          "NOT expose data",
          "Verify only own data",
          "Verify no data on refusal",
          ~s([&quot;A&quot;,&quot;B&quot;])
        ],
        do: assert(page.resp_body =~ text)
  end

  test "reject invalid definitions without losing or interpreting edits", %{
    auth: auth,
    form: form
  } do
    form = put_in(form, ~w(spec behavior), "</textarea><script>alert(1)</script>")

    for {path, value, message} <- [
          {~w(tasks 1 id), "../bad", "valid ID"},
          {~w(tasks 2 id), "A", "unique task IDs"},
          {~w(tasks 1 depends_on), "B", "invalid dependencies"},
          {~w(tasks 2 depends_on), "missing", "invalid dependencies"},
          {~w(tasks 2 context), " ", "Context paths"},
          {~w(tasks 2 context), "missing.ex", "Check context"},
          {~w(tasks 1 context), "../outside", "invalid task"},
          {~w(tasks 2 inputs), "", "Required inputs"},
          {~w(tasks 2 check), "", "Independent domain check"},
          {~w(tasks 1 prompts), "build/implement-backend", "prompts"},
          {~w(tasks 1 prompts), "build/000000000000-unknown.md", "pinned catalog"},
          {~w(tasks 2 covers), "R1", "Assign scenario R2"},
          {~w(tasks 2 covers), "R2 R3", "existing scenario"},
          {~w(spec questions), "Which input?", "Resolve open questions"},
          {~w(spec spec), "..", "valid specification ID"}
        ] do
      page = post(auth, put_in(form, path, value), "export")
      assert page.status == 422
      assert page.resp_body =~ message
      assert page.resp_body =~ "&lt;script&gt;"
      refute page.resp_body =~ "<script>"
      assert page.resp_body =~ "Patch and tests"
    end
  end

  test "bounded forms and stale pins", %{auth: auth, form: form, root: root} do
    page = post(auth, put_in(form, ~w(tasks 1 inputs), String.duplicate("x", 4097)))
    assert page.status == 413
    assert page.resp_body =~ "Patch and tests"
    too_many = Map.new(1..25, &{to_string(&1), form["tasks"]["1"]})
    assert post(auth, Map.put(form, "tasks", too_many)).status == 413

    large =
      Map.new(
        1..16,
        &{to_string(&1),
         %{"inputs" => String.duplicate("x", 4096), "output" => String.duplicate("y", 4096)}}
      )

    assert post(auth, Map.put(form, "tasks", large)).status == 413
    assert post(auth, put_in(form, ["tasks"], %{"2" => %{"id" => "B"}})).status == 400
    assert post(auth, put_in(form, ~w(tasks 1 id), %{"bad" => "shape"})).status == 400
    File.write!(Path.join(root, "account.ex"), "new behavior")
    new_source = commit(root)
    page = post(auth, form, "export")
    assert page.status == 409
    assert page.resp_body =~ "Stale source revision"
    assert page.resp_body =~ "Patch and tests"

    assert post(auth, form, "repin:" <> new_source).resp_body =~
             ~s(name="source" value="#{new_source}")
  end

  defp serve(ctx, config) do
    start_supervised!({Store, {Path.join(ctx.tmp_dir, "history.sqlite3"), config}})

    server =
      start_supervised!(
        {Bandit, plug: {Web, config}, ip: {127, 0, 0, 1}, port: 0, startup_log: false},
        id: :http
      )

    {:ok, {_, port}} = ThousandIsland.listener_info(server)
    [{"AGENT_TALK_PORT", to_string(port)}, {"AGENT_TALK_CONFIG", ctx.config_file}]
  end

  defp author(ctx) do
    grants = :ets.new(:grants, [:set])
    session = Base.url_encode64(:crypto.strong_rand_bytes(32), padding: false)
    grant = {session, {"p1", :draft_author}}
    :ets.insert(grants, {grant, System.monotonic_time(:second) + 300})
    lookup = fn key, pair -> :ets.lookup_element(grants, {key, pair}, 2, nil) end

    config =
      ctx.config
      |> put_in([:projects, "p1", :local_browsing], true)
      |> Map.put(:draft_expiry, lookup)

    env = serve(ctx, config)
    url = "http://127.0.0.1:" <> Map.fetch!(Map.new(env), "AGENT_TALK_PORT")
    {env, url, "agent_talk_project=" <> session, grants, grant}
  end

  defp request(url, cookie, opts \\ []) do
    target = to_charlist(url <> Keyword.get(opts, :path, @path))
    headers = [{~c"cookie", to_charlist(cookie)}]

    {method, req} =
      if body = opts[:body] do
        origin = Keyword.get(opts, :origin, url)
        headers = if origin, do: [{~c"origin", to_charlist(origin)} | headers], else: headers

        {:post,
         {target, headers, Keyword.get(opts, :type, ~c"application/x-www-form-urlencoded"), body}}
      else
        {:get, {target, headers}}
      end

    {:ok, {{_, status, _}, headers, bytes}} =
      :httpc.request(method, req, [autoredirect: false], body_format: :binary)

    {status, Map.new(headers), bytes}
  end

  defp browser_form(url, cookie, form) do
    assert {200, headers, page} = request(url, cookie)
    assert headers[~c"referrer-policy"] == ~c"same-origin"
    assert headers[~c"cache-control"] == ~c"private, no-store"
    assert page =~ "/assets/dashboard.css"
    assert page =~ "build/01af86549eb8-implement-backend.md"
    [_, token] = Regex.run(~r/name="csrf" value="([^"]+)"/, page)
    Map.put(form, "csrf", token)
  end

  defp encode(form, action \\ "export"),
    do: Plug.Conn.Query.encode(Map.put(form, "action", action))

  test "normal server configuration has no grant issuer, even on a shared registration", ctx do
    config = put_in(ctx.config, [:projects, "p1", :local_browsing], true)
    env = serve(ctx, config)
    url = "http://127.0.0.1:" <> Map.fetch!(Map.new(env), "AGENT_TALK_PORT")
    cookie = "agent_talk_project=untrusted"
    assert {404, _, _} = request(url, cookie)
    assert {404, _, _} = request(url, cookie, body: encode(ctx.form))
    assert {200, _, page} = request(url, cookie, path: "/projects/p1")
    refute page =~ @path
    conn = Plug.Test.conn(:get, "http://127.0.0.1" <> @path)

    for invalid <- [
          %{conn | host: "localhost"},
          %{conn | remote_ip: {10, 0, 0, 1}},
          %{conn | method: "PUT"},
          Plug.Conn.put_req_header(conn, "origin", "null")
        ] do
      assert Web.call(invalid, config).status == 403
    end
  end

  test "loopback planning requires a live grant for this project and action on every request",
       ctx do
    {_, url, cookie, grants, {session, _} = grant} = author(ctx)
    assert {200, _, page} = request(url, cookie, path: "/projects/p1")
    assert page =~ @path
    assert page =~ "No active plan"
    assert {200, _, reader} = request(url, "", path: "/projects/p1")
    refute reader =~ @path
    form = browser_form(url, cookie, ctx.form)
    body = encode(form)
    {:ok, review} = Store.review(Store.review_code(), :login)

    for other <- ["", "agent_talk_review=" <> review, "agent_talk_project=" <> review] do
      assert {404, _, _} = request(url, other)
      assert {404, _, _} = request(url, other, body: body)
    end

    :ets.insert(grants, {{session, {"p2", :preview}}, System.monotonic_time(:second) + 60})

    for id <- ~w(p2 unknown) do
      path = "/projects/#{id}/plan"
      assert {404, _, _} = request(url, cookie, path: path)
      assert {404, _, _} = request(url, cookie, path: path, body: body)
    end

    :ets.insert(grants, {grant, System.monotonic_time(:second)})
    assert {404, _, _} = request(url, cookie)
    assert {404, _, _} = request(url, cookie, body: body)
    :ets.insert(grants, {grant, System.monotonic_time(:second) + 60})
    assert {200, _, _} = request(url, cookie)
    :ets.delete(grants, grant)
    assert {404, _, _} = request(url, cookie)
    assert {404, _, _} = request(url, cookie, body: body)
    assert {[], []} = Store.snapshot()
    assert git(ctx.root, ~w(status --porcelain)) == ""
  end

  test "planning rejects ambiguous and oversized forms, cross-origin and forged submissions",
       ctx do
    {_, url, cookie, _, {session, _}} = author(ctx)
    form = browser_form(url, cookie, ctx.form)
    body = encode(form)

    for options <- [
          [origin: nil],
          [origin: "null"],
          [origin: url <> "1"],
          [type: ~c"application/json"],
          [path: @path <> "?action=export"]
        ] do
      assert {403, _, _} = request(url, cookie, [body: body] ++ options)
    end

    for token <- [
          "",
          AgentTalk.Browser.csrf(session, "/projects/p2/plan"),
          AgentTalk.Browser.csrf("another", @path)
        ] do
      assert {403, _, _} = request(url, cookie, body: encode(%{form | "csrf" => token}))
    end

    assert {403, _, _} = request(url, cookie, body: encode(Map.delete(form, "csrf")))

    for extra <-
          ~w(action=validate %61ction=export spec[request]=again tasks=bad tasks[1]=bad tasks[01][id]=x tasks[1][id]extra=a tasks[][id]=x tasks[1][id][x]=x csrf[]=x project_id=p2 spec[bad]=%ZZ spec[bad]=%FF) do
      assert {400, _, _} = request(url, cookie, body: body <> "&" <> extra)
    end

    assert {413, _, _} = request(url, cookie, body: String.duplicate("x", 524_289))
    assert {400, _, _} = request(url, cookie, body: String.duplicate("x", 524_288))

    large =
      Map.new(
        1..20,
        &{to_string(&1),
         %{"inputs" => String.duplicate("x", 4096), "check" => String.duplicate("y", 4096)}}
      )

    assert {413, _, _} = request(url, cookie, body: encode(%{form | "tasks" => large}))

    assert {422, _, page} =
             request(url, cookie, body: encode(put_in(form, ~w(spec questions), "Still open")))

    assert page =~ "Still open"
    assert page =~ "Unresolved"
    assert page =~ "Dependencies pass references, not source edits"
    assert page =~ ~s(list="activities")
    assert page =~ "Patch and tests"
    assert {200, _, page} = request(url, cookie, body: encode(form, "scenarios:remove:2"))
    refute page =~ "NOT expose data"
    assert {200, _, page} = request(url, cookie, body: encode(form, "scenarios:up:2"))
    assert page =~ "NOT expose data"
    File.write!(Path.join(ctx.root, "account.ex"), "changed")
    pin = commit(ctx.root)
    assert {409, _, page} = request(url, cookie, body: body)
    assert page =~ "repin:" <> pin
    assert {200, _, page} = request(url, cookie, body: encode(form, "repin:" <> pin))
    assert page =~ ~s(name="source" value="#{pin}")
    assert page =~ "Patch and tests"
  end

  defp cli(root, env, args) do
    {body, 0} = System.cmd(@cli, args, cd: root, env: env, stderr_to_stdout: true)
    JSON.decode!(body)
  end

  test "only a separate owner transfer, registration and CLI activation makes the export previewable",
       ctx do
    %{auth: auth, form: form, root: root} = ctx
    {env, url, cookie, _, _} = author(ctx)
    assert %{"plan" => nil} = cli(root, env, ["status"])
    assert {[], []} = Store.snapshot()
    form = browser_form(url, cookie, form)
    assert {200, _, page} = request(url, cookie, body: encode(form, "validate"))
    assert page =~ "Structure valid. Not approved"
    assert {200, headers, zip} = request(url, cookie, body: encode(form))
    assert headers[~c"content-type"] == ~c"application/zip"
    assert {200, _, ^zip} = request(url, cookie, body: encode(form))
    assert {:ok, files} = :zip.extract(zip, [:memory])

    assert [
             {~c".agent-talk/specs/account.md", md},
             {~c".agent-talk/tasks/A.json", a},
             {~c".agent-talk/tasks/B.json", b}
           ] = files

    assert md =~ ctx.source
    assert md =~ "R2: MUST NOT expose data WHEN signed out THEN refuse access"
    assert md =~ "Tasks: B"
    tasks = Enum.map([a, b], &JSON.decode!/1)

    paths_in_task_order =
      ~w(build/01af86549eb8-implement-backend.md base/8843e07b0273-ponytail.md)

    assert Enum.all?(tasks, &(&1["prompts"] == paths_in_task_order))
    assert :ok = TaskDefinition.validate_set!(auth.catalog, auth.project.guidance, tasks)
    assert git(root, ~w(status --porcelain)) == ""
    assert git(root, ~w(rev-parse HEAD)) == ctx.source
    assert %{"plan" => nil} = cli(root, env, ["status"])
    assert {[], []} = Store.snapshot()
    stop_supervised!(:http)
    stop_supervised!(Store)

    # Separate owner action: review the files in a disposable clone and select them in private config.
    clone = Path.join(ctx.tmp_dir, "reviewed")
    git(root, ["clone", "-q", "--no-local", root, clone])

    for {path, data} <- files do
      file = Path.join(clone, to_string(path))
      File.mkdir_p!(Path.dirname(file))
      File.write!(file, data)
    end

    plan = %{"commit" => commit(clone), "spec" => "account", "tasks" => ~w(A B)}

    profile = %{
      "executable" => "/bin/cat",
      "args" => [],
      "timeout_ms" => 5000,
      "task" => %{
        "harness" => "test",
        "version" => "1",
        "model" => "local",
        "tools" => [],
        "target" => "api"
      }
    }

    raw =
      ctx.raw
      |> put_in(~w(projects p1 directory), clone)
      |> put_in(~w(projects p1 plan), plan)
      |> put_in(~w(projects p1 profiles planned), profile)

    File.write!(ctx.config_file, JSON.encode!(raw))
    config = Config.load!(auth.catalog, ctx.config_file)
    env = serve(ctx, config)

    assert %{
             "plan" => %{
               "tasks" => [
                 %{"id" => "A", "attempts" => []},
                 %{"id" => "B", "depends_on" => ["A"], "attempts" => []}
               ]
             }
           } = cli(clone, env, ["activate"])

    active = cli(clone, env, ["status"])

    assert post(
             %{auth | project: config.projects["p1"]},
             %{form | "source" => plan["commit"]},
             "export"
           ).status == 200

    assert cli(clone, env, ["status"]) == active
    assert git(clone, ~w(status --porcelain)) == ""
    preview = cli(clone, env, ~w(preview A))
    assert preview["commit"] == plan["commit"]
    assert preview["manifest"]["components"] == Enum.reverse(paths_in_task_order)
    assert preview["task"]["task_description"]["context"] == ["account.ex"]

    for text <- [
          "Session cookie",
          "Patch and tests",
          "Verify only own data",
          "Remove duplicate reads",
          "Run focused tests"
        ],
        do: assert(preview["input"] =~ text)

    refute preview["input"] =~ "Verify no data on refusal"

    # Local CLI can preview B without fabricating prerequisite attempts or evidence.
    project = Path.join(ctx.tmp_dir, "project.json")
    File.write!(project, JSON.encode!(auth.project.guidance))
    paths = for id <- ~w(A B), do: Path.join(clone, ".agent-talk/tasks/#{id}.json")

    {local, 0} =
      System.cmd("mix", ["task.preview", "--json", project, "B" | paths],
        env: [{"MIX_ENV", "test"}]
      )

    assert %{"depends_on" => ["A"], "input" => input, "components" => components} =
             JSON.decode!(local)

    assert components == Enum.reverse(paths_in_task_order)
    assert input =~ "Verify no data on refusal"
    assert input =~ "R2: MUST NOT expose data"

    assert {_, 1} = System.cmd(@cli, ~w(preview B), cd: clone, env: env, stderr_to_stdout: true)
    assert {[], []} = Store.snapshot()
  end
end
