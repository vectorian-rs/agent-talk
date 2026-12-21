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

    File.write!(
      Path.join(root, "agent-talk.toml"),
      "# Local checkout\nproject_id = 'p1' # identity only\n"
    )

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
    File.write!(ctx.config_file, TomlElixir.encode!(raw))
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

  defp browser(ctx, path, form \\ nil, origin \\ :local) do
    url = "http://127.0.0.1:" <> Map.fetch!(Map.new(ctx.env), "AGENT_TALK_PORT")
    target = to_charlist(url <> path)
    headers = []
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

  test "run a catalog prompt without a plan and inspect the recorded Pi answer", ctx do
    script = Path.join(ctx.tmp_dir, "fixture-pi")

    File.write!(script, """
    #!/bin/sh
    echo launch >> launches
    echo "$@" > pi-args
    /bin/cat > received
    echo '{"type":"message_end","message":{"role":"assistant","content":[{"type":"text","text":"Result <checked>"}]}}'
    echo '{"type":"agent_settled"}'
    """)

    File.chmod!(script, 0o700)

    raw = %{
      "projects" => %{"p1" => %{"directory" => ctx.root, "stack" => ["elixir"]}},
      "agents" => %{
        "fixture" => %{"executable" => script, "provider" => "local", "model" => "fixture"}
      },
      "profiles" => %{
        "pi" => %{"agent" => "fixture", "thinking" => "high"},
        "build" => %{
          "agent" => "fixture",
          "thinking" => "medium",
          "target" => "app",
          "tools" => ["edit"]
        }
      }
    }

    stop_supervised!(:http)
    stop_supervised!(Store)
    ctx = serve(ctx, raw)
    path = "/projects/p1/prompt"
    assert {200, _, project} = browser(ctx, "/projects/p1")
    assert project =~ path
    assert {200, _, page} = browser(ctx, path)
    assert page =~ "Create specification"
    assert page =~ "Pi"
    assert page =~ "fixture"
    assert page =~ "Thinking: high"
    refute page =~ "Thinking: medium"
    assert {200, _, plan} = browser(ctx, "/projects/p1/plan")
    assert plan =~ "Thinking: high"
    refute plan =~ "Thinking: medium"
    refute page =~ script
    {:ok, pack} = Prompts.compose(ctx.catalog, ["plan/create-spec"])
    activity = "plan/create-spec:" <> pack.digest
    assert page =~ activity
    [_, request] = Regex.run(~r/name="request_id" value="([^"]+)"/, page)
    input = "Check </textarea> & history"

    form = %{
      csrf: csrf(page),
      request_id: request,
      activity: activity,
      profile: "pi",
      input: input,
      action: "preview"
    }

    assert {200, _, preview} = browser(ctx, path, form)
    assert preview =~ hd(pack.components)
    assert preview =~ "Check &lt;/textarea&gt; &amp; history"
    assert preview =~ ~s(value="pi" selected)
    assert preview =~ ~s(value="#{activity}" selected)
    form = %{form | action: "run"}
    assert {403, _, _} = browser(ctx, path, form, "https://other.invalid")
    assert {403, _, _} = browser(ctx, path, %{form | csrf: "bad"})

    for invalid <- [
          %{form | input: " "},
          %{form | profile: "missing"},
          %{form | profile: "build"},
          %{form | activity: activity <> "0"},
          Map.put(form, :command, "bad")
        ] do
      assert {400, _, _} = browser(ctx, path, invalid)
    end

    assert {[], []} = Store.snapshot()
    assert {303, headers, _} = browser(ctx, path, form)
    "/review/" <> id = location = to_string(headers[~c"location"])
    assert {303, again, _} = browser(ctx, path, form)
    assert again[~c"location"] == headers[~c"location"]
    assert {409, _, _} = browser(ctx, path, %{form | input: "changed"})
    result = finished(ctx, id)
    assert result["manifest"]["digest"] == pack.digest
    assert result["pi"]["complete"]

    assert File.read!(Path.join(ctx.root, "received")) ==
             pack.prompt <> "\n# Task\n\n" <> input <> "\n"

    assert {200, _, review} = browser(ctx, location)
    assert review =~ "Result &lt;checked&gt;"
    assert review =~ "Requested thinking: high"
    assert File.read!(Path.join(ctx.root, "pi-args")) =~ "--thinking high"
    refute review =~ "Check &lt;/textarea"
    assert File.read!(Path.join(ctx.root, "launches")) == "launch\n"
  end

  defp history_attempt(ctx, profile, activity, key) do
    parts = [activity, "base/ponytail"]
    {:ok, pack} = Prompts.compose(ctx.catalog, parts)

    body =
      JSON.encode!(%{
        labels: ["p1", profile, "fixture"],
        request_id: key,
        parts: parts,
        pin: pack.digest,
        input: "private fixture"
      })

    url = ~c"http://127.0.0.1:#{Map.new(ctx.env)["AGENT_TALK_PORT"]}/start"
    headers = []

    assert {:ok, {{_, 202, _}, _, reply}} =
             :httpc.request(:post, {url, headers, ~c"application/json", body}, [],
               body_format: :binary
             )

    id = JSON.decode!(reply)["id"]
    finished(ctx, id)
    {id, pack}
  end

  test "project history links versions of one activity to independent reviews", ctx do
    exe = Path.join(ctx.tmp_dir, "fake-pi")

    File.write!(exe, """
    #!/bin/sh
    /bin/cat >/dev/null
    echo '{"type":"message_end","message":{"role":"assistant","provider":"local","model":"fixture","usage":{"input":4,"output":2,"cacheRead":3,"cacheWrite":5,"cost":{"total":0.125}}}}'
    echo '{"type":"agent_settled"}'
    """)

    File.chmod!(exe, 0o700)
    pi = %{"version" => "1", "provider" => "local", "model" => "fixture", "tools" => []}

    profiles = %{
      "fake" => %{"executable" => exe, "args" => [], "timeout_ms" => 5000, "pi" => pi},
      "fail" => %{
        "executable" => "/bin/sh",
        "args" => ["-c", "/bin/cat >/dev/null; exit 7"],
        "timeout_ms" => 5000
      }
    }

    raw = update_in(ctx.raw, ["projects", "p1", "profiles"], &Map.merge(&1, profiles))
    catalog = Prompts.validate!("prompts", File.read!("prompts/55fb8f4e4a62-config.json"))
    old = review(%{ctx | raw: raw, catalog: catalog})
    activity = "build/simplify-implementation"
    {a, first} = history_attempt(old, "a1", activity, "old")
    assert {_, 0} = cli(old, ["assess", a, "failed"])
    ctx = review(%{old | catalog: ctx.catalog})
    {b, second} = history_attempt(ctx, "fake", activity, "new")
    assert {_, 0} = cli(ctx, ["assess", b, "verified"])
    {c, _} = history_attempt(ctx, "a1", activity, "open")
    {d, _} = history_attempt(ctx, "fail", "build/implement", "broken")
    {out, 0} = cli(ctx, ~w(track p2 a2 other --request-id other))
    other = String.trim(out)
    finished(ctx, other)

    path = "/projects/p1/history"
    assert {200, _, project} = browser(ctx, "/projects/p1")
    assert project =~ ~s(href="#{path}")
    assert {200, _, all} = browser(ctx, path)
    assert all =~ "Finished · Exit 7"
    assert all =~ d
    refute all =~ other
    assert {200, _, separate} = browser(ctx, "/projects/p2/history")
    assert separate =~ other
    refute separate =~ a
    assert {404, _, _} = browser(ctx, "/projects/missing/history")
    assert {400, _, _} = browser(ctx, path <> "?page=0")
    assert {400, _, _} = browser(ctx, path <> "?activity=%FF")
    assert {403, _, _} = browser(ctx, path, %{action: "run"})
    filtered = path <> "?activity=" <> URI.encode_www_form(activity)
    assert all =~ ~s(href="#{filtered}")
    assert {200, _, page} = browser(ctx, filtered)
    refute page =~ d
    refute page =~ "private fixture"
    assert first.components != second.components

    assert [_, newest, passed, failed] =
             String.split(page, "<tbody>") |> List.last() |> String.split("<tr>")

    assert newest =~ c and newest =~ "Unassessed"
    assert passed =~ b and passed =~ "Exit 0" and passed =~ "Verified"
    assert passed =~ "fixture" and passed =~ "0.125"
    assert failed =~ a and failed =~ "Exit 0" and failed =~ "Failed"
    assert failed =~ "Unknown"

    for {id, pack, row} <- [{a, first, failed}, {b, second, passed}] do
      assert row =~ String.slice(pack.digest, 0, 12)
      assert row =~ ~s(href="/review/#{id}")
      assert {200, _, detail} = browser(ctx, "/review/" <> id)
      assert detail =~ filtered and detail =~ pack.digest and detail =~ pack.config_digest

      assert Enum.map(Regex.scan(~r{<li><code>([^<]+)</code></li>}, detail), &List.last/1) ==
               pack.components

      refute detail =~ "private fixture"

      if id == b,
        do: assert(detail =~ "Observed provider: local" and detail =~ "Uncached input: 4")
    end
  end

  test "all registered projects are available without signing in", ctx do
    assert {200, _, home} = browser(ctx, "/")
    assert home =~ ~s(href="/projects")
    assert {200, headers, list} = browser(ctx, "/projects")
    refute headers[~c"set-cookie"]
    refute list =~ "<form"
    assert list =~ "/projects/p1"
    assert list =~ "/projects/p2"
    assert {200, _, page} = browser(ctx, "/projects/p1")
    assert page =~ "No active plan"
    assert {404, _, _} = browser(ctx, "/projects/missing")
    assert {403, _, _} = browser(ctx, "/projects/p1", %{action: "run"})
    assert {403, _, _} = browser(ctx, "/projects", %{code: "unused"})
    assert {404, _, _} = browser(ctx, "/tasks/run")
    assert {200, _, review} = browser(ctx, "/review")
    refute review =~ "Sign in"
    assert {[], []} = Store.snapshot()
  end

  test "project reads reject non-loopback peers, foreign hosts and browser origins", ctx do
    File.write!(ctx.config_file, TomlElixir.encode!(ctx.raw))
    config = Config.load!(ctx.catalog, ctx.config_file)
    conn = Plug.Test.conn(:get, "http://127.0.0.1/projects/p1")
    assert Web.call(conn, config).status == 200
    assert Web.call(%{conn | remote_ip: {192, 0, 2, 1}}, config).status == 403
    assert Web.call(%{conn | host: "example.org"}, config).status == 403

    assert Web.call(Plug.Conn.put_req_header(conn, "origin", "https://example.org"), config).status ==
             403
  end

  test "a matching commit alone cannot authorize a different task set", ctx do
    ctx = review(ctx)
    plan = json(ctx, ["activate"])
    ctx = review(ctx, ["B1"])
    assert {409, _, stale} = browser(ctx, "/projects/p1")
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
    assert {200, _, list} = browser(ctx, "/projects")
    for name <- ~w(p1 p2), do: assert(list =~ "/projects/" <> name)
    assert list =~ "Active plan"
    assert list =~ "No active plan"
    assert {200, _, empty} = browser(ctx, "/projects/p2")
    assert empty =~ "No active plan"
    status = json(ctx, ["status"])
    assert {200, headers, page} = browser(ctx, "/projects/p1")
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

    assert {200, _, updated} = browser(ctx, "/projects/p1")
    assert updated =~ "1 of 2"
    assert updated =~ "Blocked: select a verified result"
    refute updated =~ evidence
    raw = put_in(ctx.raw, ["projects", "p1", "bindings"], %{"B2" => %{"B1" => id}})
    ctx = review(%{ctx | raw: raw})
    File.write!(spec, "Replacement requirements")
    next = commit(ctx.root)
    assert {200, _, pinned} = browser(ctx, "/projects/p1")
    assert pinned =~ "Verified references selected"
    refute pinned =~ "Replacement requirements"
    ctx = review(%{ctx | commit: next})
    assert {409, _, stale} = browser(ctx, "/projects/p1")
    for value <- ["Replacement requirements", "1 of 2", "Decision:"], do: refute(stale =~ value)
    replacement = json(ctx, ["activate"])
    assert {200, _, fresh} = browser(ctx, "/projects/p1")
    assert fresh =~ "Replacement requirements"
    assert fresh =~ "0 of 2"
    refute fresh =~ plan["revision"]
    refute fresh =~ "Attempt 1"
    assert json(ctx, ["status"]) == replacement
    assert {_, [_]} = Store.snapshot()
    assert git(ctx.root, ~w(status --porcelain)) == ""
  end

  defp csrf(page) do
    [_, token] = Regex.run(~r/name="csrf" value="([^"]+)"/, page)
    token
  end

  test "local review checks the result and records one decision", ctx do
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
    assert {200, _, _} = browser(ctx, "/attempts/" <> id)

    for public <- ["/", "/runs"] do
      assert {200, _, page} = browser(ctx, public)
      refute page =~ id
      refute page =~ "answer"
    end

    assert {200, _, list} = browser(ctx, "/review")
    assert list =~ path and list =~ "B1"
    assert {200, headers, page} = browser(ctx, path)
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
    assert {403, _, _} = browser(ctx, path, %{form | csrf: "invalid"})
    assert {403, _, _} = browser(ctx, path, %{form | result: "stdin"})

    assert {403, _, _} =
             browser(ctx, path, %{csrf: csrf(page), checks: String.duplicate("x", 65_537)})

    assert {403, _, _} = browser(ctx, path, form, "https://example.test")
    assert {403, _, _} = browser(ctx, path, form, nil)
    assert {422, _, _} = browser(ctx, path, form)
    assert {303, _, _} = browser(ctx, path, %{csrf: csrf(page), checks: "<independent>"})
    assert {409, _, _} = browser(ctx, path, %{csrf: csrf(page), checks: "overwrite"})
    assert {200, _, page} = browser(ctx, path)
    assert page =~ "&lt;independent&gt;"
    # Revalidate the selected file on submission, not just when rendering the form.
    file = Path.join(Path.dirname(ctx.config_file), "result-#{id}-changes")
    File.rename!(file, file <> ".held")
    assert {409, _, _} = browser(ctx, path, %{form | result: "changes"})
    assert {200, _, missing} = browser(ctx, path)
    assert missing =~ "Missing"
    refute missing =~ "&lt;script&gt;code"
    File.rename!(file <> ".held", file)
    assert {303, _, _} = browser(ctx, path, %{form | result: "changes"})
    assert {409, _, _} = browser(ctx, path, %{form | outcome: "failed"})
    result = json(ctx, ["show", id])
    assert result["outcome"] == "verified"
    assert result["output_digest"] == details["artifacts"]["changes"]["reference"]
    assert result["evidence"] == result["artifacts"]["evidence"]["reference"]
    assert {200, _, decided} = browser(ctx, path)
    assert decided =~ "Verified"
    assert decided =~ "Reviewed result: File changes · Evidence: Independent checks"
    assert decided =~ "Harness: test" and decided =~ "Requested model alias: local"
    refute decided =~ result["evidence"]
    refute decided =~ result["output_digest"]
    refute decided =~ "Record decision"
    refute headers[~c"set-cookie"]
    assert {404, _, _} = browser(ctx, "/review/" <> String.duplicate("0", 32))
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
    assert {200, _, page} = browser(ctx, "/projects/p1")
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

    assert Enum.sort(File.ls!(Path.dirname(ctx.config_file))) == ["config.toml", "pin.key"]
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
