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
    start_supervised!(AgentTalk.Runner.Group)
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
    start_supervised!({Store, {ctx.db, config}})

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
    stop_supervised!(Store)
    plan = %{"commit" => ctx.commit, "tasks" => ids, "spec" => "auth"}
    serve(ctx, put_in(ctx.raw, ["projects", "p1", "plan"], plan))
  end

  defp cli(ctx, args),
    do: System.cmd(@cli, args, env: ctx.env, cd: ctx.root, stderr_to_stdout: true)

  defp json(ctx, args) do
    {result, 0} = cli(ctx, args)
    JSON.decode!(result)
  end

  defp finished(ctx, id, tries \\ 10) do
    result = json(ctx, ["show", id])

    if result["state"] in ~w(accepted running) and tries > 0 do
      finished(ctx, id, tries - 1)
    else
      assert result["state"] == "finished"
      result
    end
  end

  defp policy(ctx) do
    script = "test ! -e .agent-talk/tasks/B2.json || exit 8; /bin/cat >> \"$1\""

    task = %{
      "harness" => "test",
      "version" => "1",
      "model" => "local",
      "tools" => [],
      "target" => "api"
    }

    profile = %{
      "executable" => "/bin/sh",
      "args" => ["-c", script, "fixture", Path.join(ctx.tmp_dir, "received")],
      "timeout_ms" => 5000,
      "task" => task
    }

    review(%{ctx | raw: put_in(ctx.raw, ["projects", "p1", "profiles", "planned"], profile)})
  end

  defp approve(ctx, preview) do
    approval = %{"id" => "review-1", "pin" => preview["task_pin"]}

    raw =
      put_in(ctx.raw, ["projects", "p1", Access.key("approvals", %{}), preview["id"]], approval)

    review(%{ctx | raw: raw})
  end

  defp run_args(p, key),
    do: [
      "run-task",
      p["id"],
      "--prompt-pin",
      p["prompt_pin"],
      "--task-pin",
      p["task_pin"],
      "--request-id",
      key
    ]

  test "one approved snapshot, explicit verified handoff, no implicit retry or progress transfer",
       ctx do
    ctx = policy(ctx)
    json(ctx, ["activate"])
    p = json(ctx, ~w(preview B1))
    assert p["profile"] == "planned"
    assert p["input"] =~ "# Task B1 (api)"
    refute p["input"] =~ "B2"
    assert {_, 1} = cli(ctx, run_args(p, "req"))
    assert {_, 1} = cli(ctx, ~w(track p1 planned B1 --request-id bypass))
    assert {_, 1} = cli(ctx, ~w(preview B2))
    ctx = approve(ctx, p)

    for key <- ~w(prompt_pin task_pin) do
      assert {_, 1} = cli(ctx, run_args(Map.put(p, key, String.duplicate("0", 64)), "req"))
    end

    assert {[], []} = Store.snapshot()
    sub = %{ctx | root: Path.join(ctx.root, ".agent-talk")}
    {out, 0} = cli(sub, run_args(p, "req"))
    assert {^out, 0} = cli(ctx, run_args(p, "req"))
    id = String.trim(out)
    assert %{"exit" => 0, "execution" => %{"approval" => "review-1"}} = finished(ctx, id)
    path = Path.join(ctx.tmp_dir, "received")
    assert File.read!(path) == p["input"]
    assert {_, 1} = cli(ctx, ~w(preview B2))
    assert {message, 1} = cli(ctx, ["assess", id, "verified"])
    assert message =~ "--output"
    assert message =~ "--evidence"
    assert %{"outcome" => nil, "evidence" => nil} = json(ctx, ["show", id])
    evidence = Prompts.hash("checks")
    output = Prompts.hash("revision")

    assert {"", 0} =
             cli(ctx, ["assess", id, "verified", "--output", output, "--evidence", evidence])

    stop_supervised!(Store)
    start_supervised!({Store, ctx.db})

    assert [%{"id" => ^id, "outcome" => "verified"}] =
             hd(json(ctx, ["status"])["plan"]["tasks"])["attempts"]

    assert {_, 1} = cli(ctx, ~w(preview B2))
    raw = put_in(ctx.raw, ["projects", "p1", "bindings"], %{"B2" => %{"B1" => id}})
    ctx = review(%{ctx | raw: raw})
    b = json(ctx, ~w(preview B2))
    assert b["prompt_pin"] == p["prompt_pin"]
    assert b["input"] =~ evidence
    assert b["input"] =~ output
    refute b["input"] =~ "# Task B1"
    ctx = approve(ctx, b)
    {retry, 0} = cli(ctx, run_args(p, "retry"))
    retry = String.trim(retry)
    assert retry != id
    assert finished(ctx, retry)["exit"] == 0
    newer = put_in(ctx.raw, ["projects", "p1", "bindings", "B2", "B1"], retry)
    ctx = review(%{ctx | raw: newer})
    assert {_, 1} = cli(ctx, ~w(preview B2))

    assert {"", 0} =
             cli(ctx, ["assess", retry, "verified", "--output", output, "--evidence", evidence])

    assert {_, 1} = cli(ctx, run_args(b, "changed-binding"))
    assert json(ctx, ~w(preview B2))["task_pin"] != b["task_pin"]
    ctx = review(%{ctx | raw: put_in(newer, ["projects", "p1", "bindings", "B2", "B1"], id)})
    assert json(ctx, ~w(preview B2))["input"] =~ id
    {second, 0} = cli(ctx, run_args(b, "second"))
    assert finished(ctx, String.trim(second))["exit"] == 0
    assert File.read!(path) == p["input"] <> p["input"] <> b["input"]
    assert {"", 0} = cli(ctx, ["assess", String.trim(second), "verified"])
    ctx = review(ctx, ["B1"])
    plan = json(ctx, ["activate"])
    assert hd(plan["plan"]["tasks"])["attempts"] == []
    assert {_, 1} = cli(ctx, run_args(p, "stale"))
    assert {^out, 0} = cli(ctx, run_args(p, "req"))
  end

  defp browser(ctx, path, cookie \\ "", form \\ nil, origin \\ :local) do
    url = "http://127.0.0.1:" <> Map.fetch!(Map.new(ctx.env), "AGENT_TALK_PORT")
    target = to_charlist(url <> path)
    headers = if cookie == "", do: [], else: [{~c"cookie", to_charlist(cookie)}]
    origin = if origin == :local, do: url, else: origin

    {method, request} =
      if form do
        headers = if origin, do: [{~c"origin", to_charlist(origin)} | headers], else: headers
        {:post, {target, headers, ~c"application/x-www-form-urlencoded", URI.encode_query(form)}}
      else
        {:get, {target, headers}}
      end

    {:ok, {{_, code, _}, headers, body}} =
      :httpc.request(method, request, [autoredirect: false], body_format: :binary)

    {code, Map.new(headers), body}
  end

  test "project navigation requires separate access", ctx do
    assert {200, _, home} = browser(ctx, "/")
    assert home =~ ~s(href="/projects")
    assert {401, _, _} = browser(ctx, "/projects/p1")
    review = sign_in(ctx)
    assert {401, _, _} = browser(ctx, "/projects/p1", review)

    assert {401, _, _} =
             browser(ctx, "/projects/p1", String.replace(review, "_review", "_projects"))
  end

  defp project_login(ctx, ids) do
    code = Store.project_code(ids)
    assert {403, _, _} = browser(ctx, "/projects", "", %{code: code}, "null")
    assert {303, headers, _} = browser(ctx, "/projects", "", %{code: code})
    assert headers[~c"location"] == ~c"/projects"
    header = to_string(headers[~c"set-cookie"])
    for attr <- ["HttpOnly", "SameSite=Strict", "path=/projects"], do: assert(header =~ attr)
    assert {403, _, _} = browser(ctx, "/projects", "", %{code: code})
    hd(String.split(header, ";"))
  end

  test "project access is scoped, revocable and cannot review or execute", ctx do
    assert {200, _, public} = browser(ctx, "/projects")
    refute public =~ "Project code"
    cookie = project_login(ctx, ["missing"])
    assert {200, _, empty} = browser(ctx, "/projects", cookie)
    assert empty =~ "No registered projects"
    scoped = project_login(ctx, ["p1"])
    assert {401, _, _} = browser(ctx, "/projects/p1", cookie)
    assert {200, _, list} = browser(ctx, "/projects", scoped)
    assert list =~ "/projects/p1"
    refute list =~ "/projects/p2"
    assert {404, _, denied} = browser(ctx, "/projects/p2", scoped)
    assert {404, _, ^denied} = browser(ctx, "/projects/missing", scoped)
    assert {403, _, _} = browser(ctx, "/projects/p1", scoped, %{action: "run"})
    assert {401, _, _} = browser(ctx, "/tasks/run", scoped)

    assert {200, _, review} =
             browser(ctx, "/review", String.replace(scoped, "_projects", "_review"))

    assert review =~ "agent-talk review"
    assert {403, _, _} = browser(ctx, "/projects", scoped, %{logout: 1, csrf: "wrong"})
    assert {303, _, _} = browser(ctx, "/projects", scoped, %{logout: 1, csrf: csrf(list)})
    assert {401, _, _} = browser(ctx, "/projects/p1", scoped)
    cookie = project_login(ctx, ["p1"])

    :sys.replace_state(Store, fn %{projects: {grant, ids}} = state ->
      %{state | projects: {%{grant | expires: System.monotonic_time(:second) - 1}, ids}}
    end)

    assert {401, _, _} = browser(ctx, "/projects/p1", cookie)
    assert {[], []} = Store.snapshot()
  end

  test "a matching commit alone cannot authorize a different task set", ctx do
    ctx = review(ctx)
    plan = json(ctx, ["activate"])
    ctx = review(ctx, ["B1"])
    cookie = project_login(ctx, ["p1"])
    assert {409, _, stale} = browser(ctx, "/projects/p1", cookie)
    assert stale =~ "Plan unavailable"
    refute stale =~ "Sign in once."
    assert plan == json(ctx, ["status"])
  end

  test "browse pinned requirements, dependency checks and replacement through the hub", ctx do
    spec = Path.join(ctx.root, ".agent-talk/specs/auth.md")
    File.write!(spec, "Decision: POST only. <script>alert(1)</script>")
    ctx = policy(%{ctx | commit: commit(ctx.root)})
    plan = json(ctx, ["activate"])["plan"]
    preview = json(ctx, ~w(preview B1))
    ctx = approve(ctx, preview)
    {out, 0} = cli(ctx, run_args(preview, "browse"))
    id = String.trim(out)
    assert finished(ctx, id)["exit"] == 0
    assert File.read!(Path.join(ctx.tmp_dir, "received")) == preview["input"]
    cookie = project_login(ctx, ~w(p2 p1))
    assert {200, _, list} = browser(ctx, "/projects", cookie)
    for name <- ~w(p1 p2), do: assert(list =~ "/projects/" <> name)
    assert list =~ "Active plan"
    assert list =~ "No active plan"
    assert {200, _, empty} = browser(ctx, "/projects/p2", cookie)
    assert empty =~ "No active plan"
    status = json(ctx, ["status"])
    assert {200, headers, page} = browser(ctx, "/projects/p1", cookie)
    assert headers[~c"cache-control"] == ~c"no-store"

    for value <- [
          ctx.commit,
          plan["revision"],
          "Decision: POST only. &lt;script&gt;",
          "0 of 2",
          "Exit 0 · Unassessed",
          "Depends on <strong>B1",
          "Blocked: independent verification required"
        ],
        do: assert(page =~ value)

    for secret <- [
          "<script>",
          ctx.root,
          ctx.raw["token"],
          preview["prompt_pin"],
          preview["task_pin"],
          id,
          preview["task"]["task_description"]["objective"]
        ],
        do: refute(page =~ secret)

    assert json(ctx, ["status"]) == status
    output = Prompts.hash("revision")
    evidence = Prompts.hash("checked fixture input")

    assert {"", 0} =
             cli(ctx, ["assess", id, "verified", "--output", output, "--evidence", evidence])

    assert {200, _, updated} = browser(ctx, "/projects/p1", cookie)
    assert updated =~ "1 of 2"
    assert updated =~ "Blocked: select a verified result"
    refute updated =~ evidence
    raw = put_in(ctx.raw, ["projects", "p1", "bindings"], %{"B2" => %{"B1" => id}})
    ctx = review(%{ctx | raw: raw})
    assert {401, _, _} = browser(ctx, "/projects/p1", cookie)
    cookie = project_login(ctx, ["p1"])
    File.write!(spec, "Replacement requirements")
    next = commit(ctx.root)
    assert {200, _, pinned} = browser(ctx, "/projects/p1", cookie)
    assert pinned =~ "Verified references selected"
    refute pinned =~ "Replacement requirements"
    ctx = review(%{ctx | commit: next})
    cookie = project_login(ctx, ["p1"])
    assert {409, _, stale} = browser(ctx, "/projects/p1", cookie)
    for value <- ["Replacement requirements", "1 of 2", "Decision:"], do: refute(stale =~ value)
    replacement = json(ctx, ["activate"])
    assert {200, _, fresh} = browser(ctx, "/projects/p1", cookie)
    assert fresh =~ "Replacement requirements"
    assert fresh =~ "0 of 2"
    refute fresh =~ plan["revision"]
    refute fresh =~ "Attempt 1"
    assert json(ctx, ["status"]) == replacement
    assert {_, [_]} = Store.snapshot()
    assert git(ctx.root, ~w(status --porcelain)) == ""
  end

  defp sign_in(ctx) do
    {out, 0} = cli(ctx, ["review"])
    code = String.trim(out)

    for origin <- [nil, "http://127.0.0.1:1", "null"] do
      assert {403, _, _} = browser(ctx, "/review", "", %{code: code}, origin)
    end

    assert {303, headers, _} = browser(ctx, "/review", "", %{code: code})
    assert headers[~c"location"] == ~c"/review"
    header = to_string(headers[~c"set-cookie"])
    for attr <- ["HttpOnly", "SameSite=Strict", "path=/review"], do: assert(header =~ attr)
    assert {403, _, _} = browser(ctx, "/review", "", %{code: code})
    hd(String.split(header, ";"))
  end

  defp csrf(page) do
    [_, token] = Regex.run(~r/name="csrf" value="([^"]+)"/, page)
    token
  end

  test "private review checks the signed-in result and records one decision", ctx do
    ctx = policy(ctx)

    raw =
      update_in(
        ctx.raw,
        ["projects", "p1", "profiles", "planned"],
        &Map.merge(&1, %{
          "args" => ["-c", "printf '<script>code</script>' > added; printf '<b>answer</b>'"],
          "retain" => ~w(output task stdin changes evidence),
          "change_paths" => ["added"],
          "retention_days" => 1
        })
      )

    ctx = review(%{ctx | raw: raw})
    json(ctx, ["activate"])
    p = json(ctx, ~w(preview B1))
    ctx = approve(ctx, p)
    {out, 0} = cli(ctx, run_args(p, "browser"))
    id = String.trim(out)
    details = finished(ctx, id)
    path = "/review/" <> id
    assert {200, _, login} = browser(ctx, "/review")
    assert login =~ "agent-talk review"
    assert {401, _, _} = browser(ctx, path)
    assert {401, _, _} = browser(ctx, "/review-code", "", %{}, nil)
    cookie = sign_in(ctx)
    assert {401, _, _} = browser(ctx, "/attempts/" <> id, cookie)

    for public <- ["/", "/runs"] do
      assert {200, _, page} = browser(ctx, public, cookie)
      refute page =~ id
      refute page =~ "answer"
    end

    assert {200, _, list} = browser(ctx, "/review", cookie)
    assert list =~ path and list =~ "B1"
    assert {200, headers, page} = browser(ctx, path, cookie)
    assert headers[~c"cache-control"] == ~c"no-store"
    assert page =~ "&lt;b&gt;answer&lt;/b&gt;"
    assert page =~ "&lt;script&gt;code&lt;/script&gt;"
    assert page =~ "added" and page =~ ctx.commit

    for secret <- [
          "<script>",
          "# Task B1",
          ctx.raw["token"],
          ctx.root,
          "Sign in once.",
          p["task_pin"]
        ],
        do: refute(page =~ secret)

    form = %{csrf: csrf(page), outcome: "verified", result: ""}
    assert {403, _, _} = browser(ctx, path, cookie, %{form | csrf: csrf(list)})
    assert {403, _, _} = browser(ctx, path, cookie, %{form | result: "stdin"})

    assert {403, _, _} =
             browser(ctx, path, cookie, %{csrf: csrf(page), checks: String.duplicate("x", 65_537)})

    assert {403, _, _} = browser(ctx, path, cookie, form, "https://example.test")
    assert {403, _, _} = browser(ctx, path, cookie, form, nil)
    assert {422, _, _} = browser(ctx, path, cookie, form)
    assert {303, _, _} = browser(ctx, path, cookie, %{csrf: csrf(page), checks: "<independent>"})
    assert {409, _, _} = browser(ctx, path, cookie, %{csrf: csrf(page), checks: "overwrite"})
    assert {200, _, page} = browser(ctx, path, cookie)
    assert page =~ "&lt;independent&gt;"
    # Revalidate the selected file on submission, not just when rendering the form.
    file = Path.join(Path.dirname(ctx.config_file), "result-#{id}-changes")
    File.rename!(file, file <> ".held")
    assert {409, _, _} = browser(ctx, path, cookie, %{form | result: "changes"})
    assert {200, _, missing} = browser(ctx, path, cookie)
    assert missing =~ "Missing"
    refute missing =~ "&lt;script&gt;code"
    File.rename!(file <> ".held", file)
    assert {303, _, _} = browser(ctx, path, cookie, %{form | result: "changes"})
    assert {409, _, _} = browser(ctx, path, cookie, %{form | outcome: "failed"})
    result = json(ctx, ["show", id])
    assert result["outcome"] == "verified"
    assert result["output_digest"] == details["artifacts"]["changes"]["reference"]
    assert result["evidence"] == result["artifacts"]["evidence"]["reference"]
    assert {200, _, decided} = browser(ctx, path, cookie)
    assert decided =~ "Verified"
    refute decided =~ "Record decision"
    assert {303, _, _} = browser(ctx, "/review", cookie, %{csrf: csrf(list), logout: "1"})
    assert {401, _, _} = browser(ctx, path, cookie)
    assert {401, _, _} = browser(ctx, path, cookie, form)
  end

  test "review access expires, rotates and cannot survive restart", ctx do
    {code, 0} = cli(ctx, ["review"])
    :sys.replace_state(Store, &put_in(&1.review.expires, System.monotonic_time(:second) - 1))
    assert {403, _, _} = browser(ctx, "/review", "", %{code: String.trim(code)})
    cookie = sign_in(ctx)
    assert {404, _, _} = browser(ctx, "/review/" <> String.duplicate("0", 32), cookie)
    newer = sign_in(ctx)
    assert {200, _, page} = browser(ctx, "/review", cookie)
    assert page =~ "agent-talk review"
    :sys.replace_state(Store, &put_in(&1.review.expires, System.monotonic_time(:second) - 1))
    assert {200, _, expired} = browser(ctx, "/review", newer)
    assert expired =~ "agent-talk review"
    cookie = sign_in(ctx)
    ctx = review(ctx)
    assert {200, _, restarted} = browser(ctx, "/review", cookie)
    assert restarted =~ "agent-talk review"
  end

  test "inspect a reviewed change and bind only available local results", ctx do
    File.write!(Path.join(ctx.root, "edit"), "before")
    File.write!(Path.join(ctx.root, "remove"), "old")
    ctx = policy(%{ctx | commit: commit(ctx.root)})
    report = File.read!("examples/checkout/report.json")

    script =
      """
      /bin/cat >/dev/null
      printf new > added
      /bin/chmod +x added
      printf 'after ✓' > edit
      /bin/rm remove
      printf private-unlisted > unlisted
      printf '%s' '$REPORT'
      """
      |> String.replace("$REPORT", report)

    raw =
      update_in(
        ctx.raw,
        ["projects", "p1", "profiles", "planned"],
        &Map.merge(&1, %{
          "args" => ["-c", script],
          "retention_days" => 1,
          "retain" => ~w(task stdin output changes evidence),
          "report" => "v1",
          "change_paths" => ~w(added edit remove agent-talk.toml)
        })
      )

    ctx = review(%{ctx | raw: raw})
    json(ctx, ["activate"])
    p = json(ctx, ~w(preview B1))
    ctx = approve(ctx, p)
    {out, 0} = cli(ctx, run_args(p, "edit"))
    id = String.trim(out)
    result = finished(ctx, id)
    assert result["exit"] == 0
    assert result["outcome"] == nil
    artifacts = result["artifacts"]
    assert JSON.decode!(artifacts["task"]["content"]) == p["task"]
    assert artifacts["stdin"]["content"] == p["input"]
    assert artifacts["output"]["content"] == report

    assert JSON.decode!(artifacts["changes"]["content"]) == [
             %{"path" => "added", "file" => %{"text" => "new", "executable" => true}},
             %{"path" => "edit", "file" => %{"text" => "after ✓", "executable" => false}},
             %{"path" => "remove", "file" => nil}
           ]

    assert git(ctx.root, ~w(status --porcelain)) == ""
    assert artifacts["evidence"]["status"] == "incomplete"
    output = artifacts["changes"]["reference"]

    {body, 0} =
      System.cmd(
        "/bin/sh",
        ["-c", ~s(printf private-checks | "$1" evidence "$2"), "fixture", @cli, id],
        env: ctx.env
      )

    evidence = JSON.decode!(body)["reference"]
    assert evidence =~ "local:evidence:"

    assert {_, 1} =
             cli(ctx, ["assess", id, "verified", "--output", evidence, "--evidence", output])

    args = ["assess", id, "verified", "--output", output, "--evidence", evidence]

    assert [0, 1] ==
             1..2
             |> Task.async_stream(fn _ -> cli(ctx, args) end)
             |> Enum.map(fn {:ok, {_, code}} -> code end)
             |> Enum.sort()

    raw = put_in(ctx.raw, ["projects", "p1", "bindings"], %{"B2" => %{"B1" => id}})
    ctx = review(%{ctx | raw: raw})
    assert json(ctx, ["show", id])["artifacts"]["evidence"]["content"] == "private-checks"
    b = json(ctx, ~w(preview B2))
    assert b["input"] =~ output and b["input"] =~ evidence
    refute b["input"] =~ "private-checks"
    refute b["input"] =~ "after ✓"
    ctx = approve(ctx, b)

    :ok =
      Exqlite.Sqlite3.execute(
        :sys.get_state(Store).db,
        "UPDATE artifacts SET expires=0 WHERE kind='evidence'"
      )

    assert {_, 1} = cli(ctx, ~w(preview B2))
    assert {_, 1} = cli(ctx, run_args(b, "expired"))
    assert {200, _, page} = browser(ctx, "/projects/p1", project_login(ctx, ["p1"]))
    assert page =~ "1 of 2"
    assert page =~ "Blocked: result or evidence unavailable"
    for private <- ["private-checks", report, output, evidence], do: refute(page =~ private)
    assert json(ctx, ["show", id])["outcome"] == "verified"

    for private <- ["private-checks", "private-unlisted", "after ✓", report],
        do: refute(File.read!(ctx.db) =~ private)
  end

  test "unsupported changes and an invalid report do not hide the command result", ctx do
    ctx = policy(ctx)
    script = "/bin/cat >/dev/null; /bin/ln -s . alias; echo private-invalid; exit 7"

    raw =
      update_in(
        ctx.raw,
        ["projects", "p1", "profiles", "planned"],
        &Map.merge(&1, %{
          "args" => ["-c", script],
          "retention_days" => 1,
          "retain" => ~w(output changes),
          "report" => "v1",
          "change_paths" => ["alias/agent-talk.toml"]
        })
      )

    ctx = review(%{ctx | raw: raw})
    json(ctx, ["activate"])
    p = json(ctx, ~w(preview B1))
    ctx = approve(ctx, p)
    {out, 0} = cli(ctx, run_args(p, "unsupported"))
    id = String.trim(out)
    result = finished(ctx, id)
    assert result["exit"] == 7

    for kind <- ~w(changes output),
        do: assert(result["artifacts"][kind]["status"] == "incomplete")

    assert File.ls!(Path.dirname(ctx.config_file)) == ["config.json"]
    ctx = review(ctx, ["B1"])
    json(ctx, ["activate"])
    assert {msg, 1} = cli(ctx, ["assess", id, "verified"])
    assert msg =~ "--evidence"
    assert {"", 0} = cli(ctx, ["assess", id, "failed"])
  end

  test "pinned context and instructions, changed permissions, source and target", ctx do
    ctx = policy(ctx)
    json(ctx, ["activate"])
    before = json(ctx, ~w(preview B1))
    ctx = approve(ctx, before)

    changed =
      put_in(ctx.raw, ["projects", "p1", "profiles", "planned", "task", "tools"], ["bash"])

    assert {_, 1} = cli(review(%{ctx | raw: changed}), ~w(preview B1))
    path = Path.join(ctx.root, ".agent-talk/tasks/B1.json")

    task =
      File.read!(path) |> JSON.decode!() |> put_in(["task_description", "context"], ["lib/start"])

    File.write!(path, JSON.encode!(%{task | "target" => "web"}))

    new =
      ctx.raw
      |> put_in(["projects", "p1", "targets", "web"], [])
      |> put_in(["projects", "p1", "profiles", "planned", "task", "target"], "web")

    ctx = review(%{ctx | commit: commit(ctx.root), raw: new})
    assert {_, 1} = cli(ctx, ["activate"])
    File.mkdir!(Path.join(ctx.root, "lib"))

    for {name, text} <- [
          {"AGENTS.md", "root"},
          {"lib/AGENTS.md", "nested"},
          {"lib/start", "check"}
        ],
        do: File.write!(Path.join(ctx.root, name), text)

    ctx = review(%{ctx | commit: commit(ctx.root)})
    assert {_, 1} = cli(ctx, run_args(before, "old"))
    json(ctx, ["activate"])
    after_change = json(ctx, ~w(preview B1))
    assert after_change["prompt_pin"] == before["prompt_pin"]
    refute after_change["task_pin"] == before["task_pin"]
    assert after_change["input"] =~ "root\n\n# lib/AGENTS.md\n\nnested\n\n# Task B1 (web)"
    File.write!(Path.join(ctx.root, "AGENTS.md"), "unreviewed")
    assert json(ctx, ~w(preview B1)) == after_change
    assert {_, 1} = cli(ctx, run_args(after_change, "no-approval"))
    assert {[], []} = Store.snapshot()
  end

  test "activation ignores unrelated symlinks but preview rejects an unsafe snapshot", ctx do
    File.ln_s!("agent-talk.toml", Path.join(ctx.root, "unrelated"))
    ctx = policy(%{ctx | commit: commit(ctx.root)})
    assert %{"plan" => %{"revision" => _}} = json(ctx, ["activate"])
    assert {_, 1} = cli(ctx, ["preview", "B1"])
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
    nested = %{ctx | root: child}
    assert {_, 1} = cli(nested, ["status"])
    file = Path.join(ctx.root, "agent-talk.toml")
    File.cp!(file, Path.join(child, "agent-talk.toml"))
    assert {_, 1} = cli(nested, ["status"])
    File.rm!(file)
    File.ln_s!("child/agent-talk.toml", file)
    assert {_, 1} = cli(ctx, ["status"])
    File.rm!(file)

    for content <- [
          ~s(project_id="unknown"),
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
    File.rename!(path, path <> ".source")
    File.ln_s!("B2.json.source", path)
    bad = review(%{ctx | commit: commit(ctx.root)})
    assert {_, 1} = cli(bad, ["activate"])
    assert json(bad, ["status"]) == plan
  end
end
