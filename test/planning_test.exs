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

    context = %{
      project_id: "p1",
      project: config.projects["p1"],
      catalog: catalog,
      csrf: "test-token"
    }

    %{
      context: context,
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

  defp post(context, form, action \\ "validate") do
    body = Map.put(form, "action", action) |> Plug.Conn.Query.encode() |> Plug.Conn.Query.decode()
    Plug.Test.conn(:post, @path, body) |> Planning.call(context)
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

  test "draft project must match the route", %{context: context, form: form} do
    assert post(%{context | project_id: "p2"}, form, "export").status == 403
    assert post(context, Map.put(form, "project_id", "p2")).status == 400
  end

  test "start with a request, refine, add a refusal and order dependent tasks", ctx do
    %{context: context, form: form} = ctx
    assert context.project.plan == nil
    page = Planning.call(Plug.Test.conn(:get, @path), context)
    assert page.status == 200
    assert page.resp_body =~ ctx.source
    assert page.resp_body =~ ~s(name="csrf" value="test-token")
    assert Plug.Conn.get_resp_header(page, "cache-control") == ["private, no-store"]

    first =
      form |> Map.drop(~w(scenarios tasks)) |> put_in(["spec", "behavior"], "Initial requirement")

    added = post(context, first, "scenarios:add").resp_body
    assert added =~ "Initial requirement"
    assert added =~ "scenarios[1][must]"
    refined = update_in(form["scenarios"], &Map.delete(&1, "2"))
    assert post(context, refined, "scenarios:add").resp_body =~ "Only owners see their account"
    assert post(context, form, "tasks:add").resp_body =~ "tasks[3][inputs]"
    assert post(context, form, "tasks:up:2").resp_body =~ ~s([&quot;B&quot;,&quot;A&quot;])
    assert post(context, form, "tasks:remove:2").resp_body =~ "R2: Missing coverage"
    page = post(context, form)
    assert page.status == 200

    for text <- [
          "Structure valid. Not approved",
          ~s(href="#task-A">A</a>),
          ~s(href="#task-B">B</a>),
          "NOT expose data",
          "Verify only own data",
          "Verify no data on refusal",
          ~s([&quot;A&quot;,&quot;B&quot;])
        ],
        do: assert(page.resp_body =~ text)
  end

  test "reject invalid definitions without losing or interpreting edits", %{
    context: context,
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
      page = post(context, put_in(form, path, value), "export")
      assert page.status == 422
      assert page.resp_body =~ message
      assert page.resp_body =~ "&lt;script&gt;"
      refute page.resp_body =~ "<script>"
      assert page.resp_body =~ "Patch and tests"
    end
  end

  test "bounded forms and stale pins", %{context: context, form: form, root: root} do
    page = post(context, put_in(form, ~w(tasks 1 inputs), String.duplicate("x", 4097)))
    assert page.status == 413
    assert page.resp_body =~ "Patch and tests"
    too_many = Map.new(1..25, &{to_string(&1), form["tasks"]["1"]})
    assert post(context, Map.put(form, "tasks", too_many)).status == 413

    large =
      Map.new(
        1..16,
        &{to_string(&1),
         %{"inputs" => String.duplicate("x", 4096), "output" => String.duplicate("y", 4096)}}
      )

    assert post(context, Map.put(form, "tasks", large)).status == 413
    assert post(context, put_in(form, ["tasks"], %{"2" => %{"id" => "B"}})).status == 400
    assert post(context, put_in(form, ~w(tasks 1 id), %{"bad" => "shape"})).status == 400
    File.write!(Path.join(root, "account.ex"), "new behavior")
    new_source = commit(root)
    page = post(context, form, "export")
    assert page.status == 409
    assert page.resp_body =~ "Stale source revision"
    assert page.resp_body =~ "Patch and tests"

    assert post(context, form, "repin:" <> new_source).resp_body =~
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

  defp local_hub(ctx) do
    env = serve(ctx, ctx.config)
    url = "http://127.0.0.1:" <> Map.fetch!(Map.new(env), "AGENT_TALK_PORT")
    {env, url}
  end

  defp request(url, opts \\ []) do
    target = to_charlist(url <> Keyword.get(opts, :path, @path))
    headers = []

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

  defp browser_form(url, form) do
    assert {200, headers, page} = request(url)
    assert headers[~c"referrer-policy"] == ~c"same-origin"
    assert headers[~c"cache-control"] == ~c"private, no-store"
    assert page =~ "/assets/dashboard.css"
    assert page =~ "build/01af86549eb8-implement-backend.md"
    [_, token] = Regex.run(~r/name="csrf" value="([^"]+)"/, page)
    Map.put(form, "csrf", token)
  end

  defp encode(form, action \\ "export"),
    do: Plug.Conn.Query.encode(Map.put(form, "action", action))

  test "loopback planning opens directly without cookies", ctx do
    {_, url} = local_hub(ctx)
    config = ctx.config
    assert {200, headers, page} = request(url, path: "/projects/p1")
    refute headers[~c"set-cookie"]
    assert page =~ @path
    assert {200, _, editor} = request(url)
    refute editor =~ "Prompt execution history"
    form = browser_form(url, ctx.form)
    assert {404, _, _} = request(url, path: "/projects/unknown/plan")
    assert {404, _, _} = request(url, path: "/projects/unknown/plan", body: encode(form))
    assert {[], []} = Store.snapshot()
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

  test "planning rejects ambiguous and oversized forms, cross-origin and forged submissions",
       ctx do
    {_, url} = local_hub(ctx)
    form = browser_form(url, ctx.form)
    body = encode(form)

    for options <- [
          [origin: nil],
          [origin: "null"],
          [origin: url <> "1"],
          [type: ~c"application/json"],
          [path: @path <> "?action=export"]
        ] do
      assert {403, _, _} = request(url, [body: body] ++ options)
    end

    for token <- [
          "",
          AgentTalk.Browser.csrf(ctx.config, "/projects/p2/plan"),
          AgentTalk.Browser.csrf(%{csrf_key: :crypto.strong_rand_bytes(32)}, @path)
        ] do
      assert {403, _, _} = request(url, body: encode(%{form | "csrf" => token}))
    end

    assert {403, _, _} = request(url, body: encode(Map.delete(form, "csrf")))

    for extra <-
          ~w(action=validate %61ction=export spec[request]=again tasks=bad tasks[1]=bad tasks[01][id]=x tasks[1][id]extra=a tasks[][id]=x tasks[1][id][x]=x csrf[]=x project_id=p2 spec[bad]=%ZZ spec[bad]=%FF) do
      assert {400, _, _} = request(url, body: body <> "&" <> extra)
    end

    assert {413, _, _} = request(url, body: String.duplicate("x", 524_289))
    assert {400, _, _} = request(url, body: String.duplicate("x", 524_288))

    large =
      Map.new(
        1..20,
        &{to_string(&1),
         %{"inputs" => String.duplicate("x", 4096), "check" => String.duplicate("y", 4096)}}
      )

    assert {413, _, _} = request(url, body: encode(%{form | "tasks" => large}))

    assert {422, _, page} =
             request(url, body: encode(put_in(form, ~w(spec questions), "Still open")))

    assert page =~ "Still open"
    assert page =~ "Unresolved"
    assert page =~ "Dependencies pass references, not source edits"
    assert page =~ ~s(list="activities")
    assert page =~ "Patch and tests"
    assert {200, _, page} = request(url, body: encode(form, "scenarios:remove:2"))
    refute page =~ "NOT expose data"
    assert {200, _, page} = request(url, body: encode(form, "scenarios:up:2"))
    assert page =~ "NOT expose data"
    File.write!(Path.join(ctx.root, "account.ex"), "changed")
    pin = commit(ctx.root)
    assert {409, _, page} = request(url, body: body)
    assert page =~ "repin:" <> pin
    assert {200, _, page} = request(url, body: encode(form, "repin:" <> pin))
    assert page =~ ~s(name="source" value="#{pin}")
    assert page =~ "Patch and tests"
  end

  defp cli(root, env, args) do
    {body, 0} = System.cmd(@cli, args, cd: root, env: env, stderr_to_stdout: true)
    JSON.decode!(body)
  end

  defp register(%{root: root, context: context} = ctx, files, spec, ids) do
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

    plan = %{"commit" => commit(clone), "spec" => spec, "tasks" => ids}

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

    File.write!(ctx.config_file, TomlElixir.encode!(raw))
    config = Config.load!(context.catalog, ctx.config_file)
    env = serve(ctx, config)

    {clone, plan, config, env}
  end

  describe "feature generation over loopback" do
    setup ctx do
      start_supervised!(AgentTalk.Runner.Group)
      start_supervised!({Task.Supervisor, name: AgentTalk.Workers})
      script = Path.join(ctx.tmp_dir, "fixture-agent")

      File.write!(script, """
      #!/bin/sh
      /bin/cat > ../received
      /bin/cat ../answer
      exit $(/bin/cat ../exit)
      """)

      File.chmod!(script, 0o700)

      profile = %{
        "executable" => script,
        "args" => [],
        "timeout_ms" => 5000,
        "retain" => ["output"],
        "retention_days" => 1
      }

      raw = put_in(ctx.raw, ~w(projects p1 profiles fixture), profile)
      File.write!(ctx.config_file, TomlElixir.encode!(raw))
      {_, url} = local_hub(%{ctx | config: Config.load!(ctx.context.catalog, ctx.config_file)})
      assert {200, _, page} = request(url)
      assert page =~ "New feature"
      assert page =~ ~s(value="fixture")
      refute page =~ ~s(value="a1")

      %{
        url: url,
        initial:
          browser_form(url, %{"source" => ctx.source, "profile" => "fixture", "context" => ""})
      }
    end

    test "review and refine two unrelated specifications, repair coverage and export v1", ctx do
      history =
        history_form(ctx.form)
        |> put_in(~w(spec spec), "prompt-execution-history")
        |> put_in(
          ~w(spec request),
          "I want to understand which prompt versions were used in previous executions, what they produced, how much they cost and whether they satisfied the original requirements."
        )

      for {name, fixture} <- [
            {"Prompt Execution History", history},
            {"Account privacy", ctx.form}
          ] do
        spec = fixture["spec"]
        id = spec["spec"]
        scenarios = Map.values(fixture["scenarios"])

        initial =
          Map.merge(ctx.initial, %{
            "name" => name,
            "context" => spec["findings"],
            "spec" => Map.take(spec, ~w(spec request))
          })

        answer = spec |> Map.drop(~w(spec request)) |> Map.put("scenarios", scenarios)
        {action, input} = generate(ctx, initial, "spec", JSON.encode!(answer))
        assert input["spec_path"] == ".agent-talk/specs/#{id}.md"
        assert input["name"] == name
        assert input["request"] == spec["request"]
        assert input["context"] == spec["findings"]

        assert {422, _, _} =
                 request(ctx.url, body: encode(Map.put(initial, "name", "Other"), action))

        assert {200, _, page} = request(ctx.url, body: encode(initial, action))
        assert page =~ "Imported for review. Not approved"
        assert page =~ spec["behavior"]
        assert page =~ "R1: Missing coverage"
        reviewed = read_draft(page, initial)
        assert reviewed["spec"] == spec
        assert reviewed["scenarios"] == fixture["scenarios"]
        reviewed = put_in(reviewed, ~w(spec decisions), "Refined after inspection")
        ids = for i <- 1..map_size(fixture["tasks"]), do: "#{id}-0#{i}"

        tasks =
          for {task, i} <- Enum.with_index(Map.values(fixture["tasks"])) do
            covers = if i == length(ids) - 1, do: ["R1"], else: String.split(task["covers"])

            %{
              "id" => Enum.at(ids, i),
              "version" => 1,
              "target" => "api",
              "harness" => "test",
              "model" => "local",
              "tools" => [],
              "prompts" => String.split(task["prompts"]),
              "depends_on" => Enum.take(ids, i),
              "task_description" => %{
                "objective" => task["objective"],
                "check" => task["check"],
                "context" => [task["context"]],
                "acceptance" =>
                  for(s <- scenarios, s["id"] in covers, do: Planning.Draft.scenario(s)),
                "constraints" => [
                  "Inputs: " <> task["inputs"],
                  "Output: " <> task["output"],
                  task["constraints"],
                  "Simplify: reuse existing checks",
                  "Retest: repeat the scenarios"
                ]
              }
            }
          end

        {action, input} = generate(ctx, reviewed, "plan", JSON.encode!(tasks))
        assert input["specification"] == reviewed["spec"]
        assert input["acceptance"] == Enum.map(scenarios, &Planning.Draft.scenario/1)
        assert input["task_schema"]["properties"]["version"] == %{"const" => 1}
        assert "build/01af86549eb8-implement-backend.md" in input["prompt_paths"]
        assert Enum.take(input["task_ids"], length(ids)) == ids
        assert {200, _, page} = request(ctx.url, body: encode(reviewed, action))
        missing = List.last(scenarios)["id"]
        assert page =~ "#{missing}: Missing coverage"
        assert page =~ "Depends on <strong>#{id}-01"

        for task <- tasks,
            key <- ~w(objective check),
            do: assert(page =~ task["task_description"][key])

        draft = read_draft(page, reviewed)
        assert {422, _, _} = request(ctx.url, body: encode(draft))
        fixed = put_in(draft, ["tasks", to_string(length(ids)), "covers"], missing)

        assert {422, _, bad_id} =
                 request(ctx.url, body: encode(put_in(fixed, ~w(tasks 1 id), "other")))

        assert bad_id =~ "use #{id}-01"
        assert {200, _, zip} = request(ctx.url, body: encode(fixed))
        assert {:ok, [{path, md} | files]} = :zip.extract(zip, [:memory])
        assert to_string(path) == ".agent-talk/specs/#{id}.md"
        assert md =~ name
        assert md =~ "Refined after inspection"

        assert Enum.map(files, &to_string(elem(&1, 0))) ==
                 Enum.map(ids, &".agent-talk/tasks/#{&1}.json")

        definitions = Enum.map(files, &JSON.decode!(elem(&1, 1)))

        assert definitions ==
                 List.update_at(
                   tasks,
                   -1,
                   &put_in(&1, ~w(task_description acceptance), [
                     Planning.Draft.scenario(List.last(scenarios))
                   ])
                 )

        assert :ok =
                 TaskDefinition.validate_set!(
                   ctx.context.catalog,
                   ctx.context.project.guidance,
                   definitions
                 )
      end

      assert git(ctx.root, ~w(status --porcelain)) == ""
    end

    test "feature IDs reserve space for the suffix and planning waits for decisions", ctx do
      form = Map.merge(ctx.form, Map.put(ctx.initial, "name", "Privacy"))

      for {n, status} <- [{37, 200}, {38, 422}] do
        form = put_in(form, ~w(spec spec), String.duplicate("a", n))
        assert {^status, _, _} = request(ctx.url, body: encode(form, "generate:spec:preview"))
      end

      open = put_in(form, ~w(spec questions), "Which policy?")
      assert {422, _, page} = request(ctx.url, body: encode(open, "generate:plan:preview"))
      assert page =~ "Which policy?"
      refute page =~ "generate:plan:run:"

      assert {422, _, _} =
               request(ctx.url,
                 body: encode(Map.put(form, "profile", "a1"), "generate:spec:preview")
               )
    end

    test "failed, ambiguous and malformed proposals preserve edits", ctx do
      form = Map.merge(ctx.form, Map.put(ctx.initial, "name", "Privacy"))

      valid =
        form["spec"]
        |> Map.drop(~w(spec request))
        |> Map.put("scenarios", Map.values(form["scenarios"]))
        |> JSON.encode!()

      for {kind, bytes, code} <- [
            {"spec", "not json", 0},
            {"spec", ~s({"a":1,"a":2}), 0},
            {"plan", ~s([{"id":"account-01"}]), 0},
            {"spec", valid, 1}
          ] do
        {action, _} = generate(ctx, form, kind, bytes, code)
        assert {422, _, page} = request(ctx.url, body: encode(form, action))
        assert page =~ if(code == 0, do: "Invalid generated", else: "No matching successful")
        assert page =~ action
        assert read_draft(page, form) == form
        refute page =~ "Imported for review"
      end
    end
  end

  defp generate(ctx, form, kind, bytes, code \\ 0) do
    File.write!(Path.join(ctx.tmp_dir, "answer"), bytes)
    File.write!(Path.join(ctx.tmp_dir, "exit"), to_string(code))
    received = Path.join(ctx.tmp_dir, "received")
    File.rm(received)
    assert {200, _, preview} = request(ctx.url, body: encode(form, "generate:#{kind}:preview"))
    if kind == "spec", do: assert(preview =~ ".agent-talk/specs/#{form["spec"]["spec"]}.md")
    [_, run] = Regex.run(~r/value="(generate:#{kind}:run:[^"]+)"/, preview)
    assert {422, _, _} = request(ctx.url, body: encode(Map.put(form, "name", "Changed"), run))
    refute File.exists?(received)
    assert {202, _, page} = request(ctx.url, body: encode(form, run))
    refute page =~ "Imported for review"
    [_, import_action, attempt] = Regex.run(~r/value="(generate:#{kind}:import:(\w+))"/, page)
    assert page =~ "/review/#{attempt}"
    result = wait_result(ctx.url, attempt, 100)
    assert result =~ "<dt>Exit</dt><dd>#{code}</dd>"

    {:ok, pack} =
      Prompts.compose(ctx.context.catalog, [
        if(kind == "spec", do: "plan/create-spec", else: "@plan")
      ])

    prefix = pack.prompt <> "\n# Task\n\n"
    stdin = File.read!(received)
    assert String.starts_with?(stdin, prefix)
    assert preview =~ Plug.HTML.html_escape(stdin)
    {import_action, JSON.decode!(String.replace_prefix(stdin, prefix, ""))}
  end

  defp wait_result(url, attempt, tries) do
    assert {200, _, page} = request(url, path: "/review/#{attempt}")

    if tries == 0 or page =~ "<dt>State</dt><dd>Finished</dd>" do
      page
    else
      Process.sleep(20)
      wait_result(url, attempt, tries - 1)
    end
  end

  defp read_draft(page, initial) do
    fields =
      Regex.scan(~r/<textarea name="([^"]+)"[^>]*>\n(.*?)<\/textarea>/s, page,
        capture: :all_but_first
      ) ++
        Regex.scan(~r/<input name="([^"]+)"[^>]*value="([^"]*)"/, page, capture: :all_but_first)

    params =
      Map.new(fields, fn [name, value] -> {name, value} end)
      |> URI.encode_query()
      |> Plug.Conn.Query.decode()

    Map.merge(Map.take(initial, ~w(source csrf profile)), params)
  end

  defp history_form(form) do
    scenario = fn id, must, condition, result ->
      %{"id" => id, "must" => must, "when" => condition, "then" => result}
    end

    task = fn id, covers, deps, objective, output, check ->
      %{
        form["tasks"]["1"]
        | "id" => id,
          "covers" => covers,
          "depends_on" => deps,
          "objective" => objective,
          "output" => output,
          "check" => check,
          "inputs" => "Fixture attempt records",
          "constraints" => "Use recorded data only",
          "context" => "agent-talk.toml",
          "simplify" => "Reuse existing display labels",
          "retest" => "Repeat the scenario checks with scripts disabled"
      }
    end

    %{
      form
      | "spec" => %{
          "spec" => "prompt-history",
          "request" => "Prompt execution history",
          "behavior" => "Inspect previous attempts after changing a prompt.",
          "findings" => "Attempts record a prompt version.",
          "constraints" => "No new trials",
          "decisions" => "Show the recorded version, never substitute the current prompt.",
          "verification" => "Compare two exit-0 attempts with opposite independent decisions.",
          "questions" => ""
        },
        "scenarios" => %{
          "1" =>
            scenario.(
              "R1",
              "list attempts newest first",
              "I choose an activity",
              "only matching attempts in this project appear"
            ),
          "2" =>
            scenario.(
              "R2",
              "preserve the exact prompt version",
              "I open an older attempt",
              "I see the version used at execution"
            ),
          "3" =>
            scenario.(
              "R3",
              "show findings",
              "I inspect a result",
              "missing decisions read Unassessed"
            ),
          "4" =>
            scenario.(
              "R4",
              "distinguish command exit from assessment",
              "I compare successful commands",
              "I can tell which passed independent review"
            )
        },
        "tasks" => %{
          "1" =>
            task.(
              "T1",
              "R1 R2",
              "",
              "List attempts by activity",
              "History with version links",
              "Check ordering and original versions"
            ),
          "2" =>
            task.(
              "T2",
              "R3",
              "T1",
              "Show review findings",
              "Decision and findings or Unassessed",
              "Inspect assessed and unassessed attempts"
            ),
          "3" =>
            task.(
              "T3",
              "R4",
              "T1 T2",
              "Compare exits and assessments",
              "Separate Exit and Assessment columns",
              "Compare two exit-0 rows. One must show Verified and the other Failed."
            )
        }
    }
  end

  test "review prompt execution history, cover R4 and follow its blocked task after activation",
       ctx do
    {_, url} = local_hub(ctx)
    form = browser_form(url, history_form(ctx.form))
    partial = update_in(form["tasks"], &Map.delete(&1, "3"))
    assert {422, _, initial} = request(url, body: encode(partial, "validate"))
    assert initial =~ "Assign scenario R4 to a task."
    assert initial =~ "R4: Missing coverage"
    assert initial =~ ~s(href="#task-T1">T1</a>)
    assert initial =~ ~s(href="#scenario-R3")
    assert initial =~ "Depends on <strong>T1"
    refute initial =~ ~s(id="task-T3")
    assert {200, _, added} = request(url, body: encode(partial, "tasks:add"))
    assert added =~ ~s(name="tasks[3][covers]")
    assert {200, _, updated} = request(url, body: encode(form, "validate"))

    assert {200, _, zip} = request(url, body: encode(form))
    assert {:ok, files} = :zip.extract(zip, [:memory])
    {clone, plan, _, env} = register(ctx, files, "prompt-history", ~w(T1 T2 T3))
    before = cli(clone, env, ["activate"])["plan"]
    url = "http://127.0.0.1:" <> Map.fetch!(Map.new(env), "AGENT_TALK_PORT")
    assert {200, _, active} = request(url, path: "/projects/p1")
    assert active =~ plan["commit"]
    assert active =~ "Blocked: independent verification required"
    assert active =~ "Approved specification"
    assert updated =~ "Draft specification"

    for page <- [updated, active] do
      refute page =~ "Missing coverage"

      assert page =~
               ~r/id="scenario-R4"[^<]*.*?href="#task-T3">T3<.*?id="execution-plan".*?href="#task-T1".*?href="#task-T2".*?href="#task-T3"/s

      assert page =~
               ~r/id="task-T3".*?Separate Exit and Assessment columns.*?One must show Verified and the other Failed.*?href="#scenario-R4"/s
    end

    assert cli(clone, env, ["status"])["plan"] == before
    assert git(clone, ~w(status --porcelain)) == ""
    assert {[], []} = Store.snapshot()
  end

  test "only a separate owner transfer, registration and CLI activation makes the export previewable",
       ctx do
    %{context: context, form: form, root: root} = ctx
    {env, url} = local_hub(ctx)
    assert %{"plan" => nil} = cli(root, env, ["status"])
    assert {[], []} = Store.snapshot()
    form = browser_form(url, form)
    assert {200, _, page} = request(url, body: encode(form, "validate"))
    assert page =~ "Structure valid. Not approved"
    assert {200, headers, zip} = request(url, body: encode(form))
    assert headers[~c"content-type"] == ~c"application/zip"
    assert {200, _, ^zip} = request(url, body: encode(form))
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

    {_, scenarios} =
      Planning.Review.specification(String.replace(md, "refuse access", "show an error"))

    assert Planning.Review.task(List.last(tasks), context.catalog, scenarios).covers == []

    paths_in_task_order =
      ~w(build/01af86549eb8-implement-backend.md base/8843e07b0273-ponytail.md)

    assert Enum.all?(tasks, &(&1["prompts"] == paths_in_task_order))
    assert :ok = TaskDefinition.validate_set!(context.catalog, context.project.guidance, tasks)
    assert git(root, ~w(status --porcelain)) == ""
    assert git(root, ~w(rev-parse HEAD)) == ctx.source
    assert %{"plan" => nil} = cli(root, env, ["status"])
    assert {[], []} = Store.snapshot()
    {clone, plan, config, env} = register(ctx, files, "account", ~w(A B))

    assert %{
             "plan" => %{
               "tasks" => [
                 %{"id" => "A", "attempts" => []},
                 %{"id" => "B", "depends_on" => ["A"], "attempts" => []}
               ]
             }
           } = cli(clone, env, ["activate"])

    active = cli(clone, env, ["status"])
    url = "http://127.0.0.1:" <> Map.fetch!(Map.new(env), "AGENT_TALK_PORT")
    assert {200, _, review} = request(url, path: "/projects/p1")

    for value <- [
          ~s(href="#task-B"),
          ~s(href="#scenario-R2"),
          "Blocked: independent verification required",
          "Patch and tests",
          "Verify no data on refusal",
          "build/implement-backend"
        ],
        do: assert(review =~ value)

    refute review =~ "Session cookie"
    refute review =~ "Remove duplicate reads"

    assert post(
             %{context | project: config.projects["p1"]},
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
    File.write!(project, JSON.encode!(context.project.guidance))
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
