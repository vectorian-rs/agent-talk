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

  defp cli(root, env, args) do
    {body, 0} = System.cmd(@cli, args, cd: root, env: env, stderr_to_stdout: true)
    JSON.decode!(body)
  end

  test "only a separate owner transfer, registration and CLI activation makes the export previewable",
       ctx do
    %{auth: auth, form: form, root: root} = ctx
    env = serve(ctx, ctx.config)
    assert %{"plan" => nil} = cli(root, env, ["status"])
    assert {[], []} = Store.snapshot()
    assert post(auth, form).status == 200
    zip = post(auth, form, "export")
    assert zip.status == 200
    assert zip.resp_body == post(auth, form, "export").resp_body
    assert {:ok, files} = :zip.extract(zip.resp_body, [:memory])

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
