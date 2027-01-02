defmodule AgentTalk.AttemptTest do
  use ExUnit.Case
  import Plug.Conn
  alias AgentTalk.{Attempt, History, Measurements, Plan, Server}
  setup {Fixture, :scratch}
  @url "http://127.0.0.1:4006"
  @plan "agent-talk/execution-plans/demo/01-demo.toml"
  @id "build.implement"
  setup %{tmp_dir: root} do
    pins = Fixture.copy(root)

    File.write!(
      Path.join(root, "agent-talk.toml"),
      ~S"""

      [tasks.implement]
      prompt = "Edit 🐥"
      [tasks.review-code]
      prompt = "Check"
      """,
      [:append]
    )

    File.mkdir_p!(Path.join(root, "prompts/plan"))

    for path <- Path.wildcard("prompts/plan/review-idea-*.md"),
        do: File.cp!(path, Path.join(root, path))

    File.write!(Path.join(root, "agent-talk/idea-demo.md"), "<idea>")
    File.write!(Path.join(root, "mise.toml"), "[tasks.verify]\nrun='false'")

    Fixture.repin(
      root,
      pins["workflows"],
      &(&1 <> "\n[workflows.check]\nphase='plan'\ntasks=['review-idea']\nrecovery=['implement']\n")
    )

    File.mkdir_p!(Path.join(root, Path.dirname(@plan)))

    File.write!(Path.join(root, @plan), """
    [plan]
    id="demo"
    goal="Demo"
    requirements=[]
    acceptance=["test"]
    [workflows.build]
    uses="develop"
    write_paths={implement=["drafts/"]}
    [workflows.check]
    """)

    for path <- ~w(AGENTS.md agent-talk/stack.md agent-talk/spec-demo.md),
        do: File.write!(Path.join(root, path), "context")

    path = System.fetch_env!("PATH")
    System.put_env("PATH", Path.expand("test/fixtures/pi") <> ":/usr/bin:/bin")
    old = System.get_env("PI_CODING_AGENT_DIR")
    System.put_env("PI_CODING_AGENT_DIR", root)

    on_exit(fn ->
      System.put_env("PATH", path)

      if old,
        do: System.put_env("PI_CODING_AGENT_DIR", old),
        else: System.delete_env("PI_CODING_AGENT_DIR")
    end)
  end

  defp git(args) do
    {out, 0} =
      System.cmd("git", ["-c", "user.name=Test", "-c", "user.email=test@example.org" | args])

    String.trim(out)
  end

  defp prerequisites do
    assert System.find_executable("pi") ==
             Path.join(hd(String.split(System.fetch_env!("PATH"), ":")), "pi")

    File.mkdir!("drafts")
    for file <- ~w(models.json auth.json), do: File.write!(file, "{}")
    System.put_env("PI_TEST_LOG", Path.expand("drafts/calls"))
    on_exit(fn -> System.delete_env("PI_TEST_LOG") end)
    git(~w(init -q))
    git(~w(commit --allow-empty -qm initial))
    base = git(~w(rev-parse HEAD))
    dir = Path.dirname(@plan)

    for id <- ~w(a b older) do
      deps = if id == "a", do: "depends_on=['older']", else: ""
      File.write!("#{dir}/77-#{id}.toml", "[plan]\nid='#{id}'\n#{deps}\n")
    end

    File.write!(@plan, String.replace(File.read!(@plan), "goal=", "depends_on=['a','b']\ngoal="))
    git(["add", dir])
    git(~w(commit -qm plans))
    sha = git(~w(rev-parse HEAD))
    git(~w(commit --allow-empty -qm later))
    {base, sha}
  end

  defp confirmation(id, sha) do
    bytes = File.read!(Path.dirname(@plan) <> "/77-#{id}.toml")
    hash = :crypto.hash(:sha256, bytes) |> Base.encode16(case: :lower)
    [spec: "demo", plan: "demo", prerequisite: id, reviewed_hash: hash, commit: sha]
  end

  defp rendered_confirmation do
    page = get("/plans?spec=demo&plan=demo").resp_body
    [form] = Regex.run(~r/<form method="post" action="\/ui\/run">.*?<\/form>/s, page)

    for [_, key, value] <- Regex.scan(~r/<input[^>]*name="([^"]+)"[^>]*value="([^"]*)"/, form),
        do: {key, value}
  end

  # Call counts cover the VM, so keep this in the synchronous attempt suite.
  defp assert_assemblies(expected, fun) do
    session = :trace.session_create(:assemblies, self(), [])
    mfa = {AgentTalk.Input, :assemble!, 3}

    try do
      1 = :trace.function(session, mfa, true, [:call_count])
      result = fun.()
      assert :trace.info(session, mfa, :call_count) == {:call_count, expected}
      result
    after
      :trace.session_destroy(session)
    end
  end

  test "only previews assemble all agents; submissions assemble once after readiness", %{
    tmp_dir: root
  } do
    File.cd!(root, fn ->
      {_, sha} = prerequisites()
      stale = params(@id)

      assert_assemblies(0, fn ->
        assert post(stale).status == 422
        for id <- ~w(a b), do: assert(post(confirmation(id, sha)).status == 303)
        assert post(Keyword.put(stale, :task, "build.review-code")).status == 422
      end)

      assert_assemblies(1, fn -> assert post(stale).resp_body =~ "Preview again" end)
      assert History.list(root) == []
      refute File.exists?("drafts/calls")

      preview = assert_assemblies(4, fn -> Plan.preview!(root, "demo", "demo") end)
      assert map_size(preview.inputs) == 4
      {:ok, input} = preview.inputs[@id]
      approved = Keyword.put(stale, :preview, Attempt.digest(preview, @id, input))
      assert_assemblies(1, fn -> assert post(approved).status == 303 end)
      assert History.get(root, 1).assembled == input.markdown

      command = next_form("build.verify")

      assert_assemblies(0, fn ->
        assert post(Map.put(command, "preview", "stale")).status == 422
      end)
    end)
  end

  test "confirmation requires the prerequisite bytes reviewed in the form", %{tmp_dir: root} do
    File.cd!(root, fn ->
      prerequisites()
      path = Path.dirname(@plan) <> "/77-a.toml"
      original = File.read!(path)
      head = git(~w(rev-parse HEAD))
      File.write!(path, original <> "# version B\n")
      fields = rendered_confirmation()
      assert %{"prerequisite" => "a", "commit" => ^head} = Map.new(fields)
      File.write!(path, original)
      stale = post(fields)
      assert stale.status == 422
      assert stale.resp_body =~ "Preview again"
      refute File.exists?(".agent-talk.sqlite3")
      assert [a, _] = Plan.preview!(root, "demo", "demo").prerequisites
      assert a.reason != nil
      assert History.list(root) == []
      refute File.exists?("drafts/calls")

      fresh = rendered_confirmation()
      assert post(List.keydelete(fresh, "reviewed_hash", 0)).status == 400
      assert post([{"reviewed_hash", a.hash} | fresh]).status == 400
      assert post([{"extra", ""} | fresh]).status == 400

      assert post(List.keyreplace(fresh, "reviewed_hash", 0, {"reviewed_hash", "bad"})).status ==
               422

      refute File.exists?(".agent-talk.sqlite3")
      assert post(fresh).status == 303
      assert [^head, _] = History.completion(root, "demo", "a", a.hash)

      alias Exqlite.Sqlite3, as: DB
      {:ok, db} = DB.open(".agent-talk.sqlite3", mode: :readonly)
      on_exit(fn -> DB.close(db) end)
      {:ok, query} = DB.prepare(db, "SELECT count(*) FROM plan_completions")
      assert {:ok, [[1]]} = DB.fetch_all(db, query)
      DB.release(db, query)

      assert History.list(root) == []
      refute File.exists?("drafts/calls")
    end)
  end

  test "only explicit same-origin confirmations unlock a separate approved attempt", %{
    tmp_dir: root
  } do
    File.cd!(root, fn ->
      {base, sha} = prerequisites()
      url = "/plans?spec=demo&plan=demo"
      page = get(url).resp_body
      assert page =~ "Confirm completion" and page =~ git(~w(rev-parse HEAD))
      refute File.exists?(".agent-talk.sqlite3")
      stale = params(@id)
      assert post(confirmation("a", sha), "https://elsewhere.test").status == 403

      for bad <- [
            base,
            "HEAD",
            "--help",
            String.slice(sha, 0, 10),
            String.duplicate("0", 40),
            git(~w(rev-parse HEAD:agent-talk))
          ] do
        assert post(confirmation("a", bad)).status == 422
      end

      assert post(confirmation("older", sha)).status == 422
      assert post(stale).status == 422
      assert post(confirmation("a", sha)).status == 303
      assert post(params(@id)).status == 422
      assert post(confirmation("b", git(~w(rev-parse HEAD)))).status == 303
      assert get(url).resp_body =~ sha
      assert post(stale).status == 422
      old = params(@id)
      git(~w(commit --allow-empty -qm advance))
      assert post(old).resp_body =~ "Preview again"

      assert post(Keyword.put(params(@id), :task, "build.review-code")).resp_body =~
               "Prerequisite"

      refute File.exists?("drafts/calls")
      assert History.list(root) == []
      refute File.exists?("drafts/report")
      assert post(params(@id)).status == 303
      assert get(url).status == 200
      assert Enum.count(File.stream!("drafts/calls")) == 1
      assert File.read!("drafts/report") == "updated\n"
      assert [%{verdict: "OK"}] = History.list(root)
    end)
  end

  test "recheck project, spec, plan bytes, ambiguity and ancestry before execution", %{
    tmp_dir: root
  } do
    File.cd!(root, fn ->
      {base, sha} = prerequisites()
      for id <- ~w(a b), do: assert(post(confirmation(id, sha)).status == 303)
      approved = params(@id)
      db = ".agent-talk.sqlite3"
      dir = Path.dirname(@plan)
      File.cp_r!(dir, Path.join(Path.dirname(dir), "other"))
      File.cp!("agent-talk/spec-demo.md", "agent-talk/spec-other.md")
      File.cp!("agent-talk/idea-demo.md", "agent-talk/idea-other.md")
      assert Attempt.blocked(Plan.preview!(root, "other", "demo"), @id) =~ "Prerequisite"
      File.mkdir!("store")
      File.cp!(db, "store/" <> db)

      assert_raise ArgumentError, ~r/Prerequisite/, fn ->
        Attempt.run!("store", "demo", "demo", @id, approved[:preview], worktree: root)
      end

      path = dir <> "/77-a.toml"
      bytes = File.read!(path)
      File.rm!(path)
      assert post(approved).status == 422
      File.write!(path, bytes <> "# changed")
      assert post(approved).status == 422
      assert post(confirmation("a", sha)).status == 422
      File.write!(path, bytes)
      duplicate = dir <> "/duplicate.toml"
      File.cp!(path, duplicate)
      git(["add", duplicate])
      git(~w(commit -qm duplicate))
      File.rm!(duplicate)
      assert post(confirmation("a", git(~w(rev-parse HEAD)))).status == 422
      git(["switch", "-qc", "side", base])
      File.cp_r!(Path.join(Path.dirname(dir), "other"), dir)
      assert post(confirmation("a", sha)).status == 422
      assert post(approved).status == 422
      refute File.exists?("drafts/calls")
      assert History.list(root) == []
      refute File.exists?("drafts/report")
    end)
  end

  defp params(id) do
    preview = Plan.preview!(File.cwd!(), "demo", "demo")
    {:ok, input} = preview.inputs[id]
    [spec: "demo", plan: "demo", task: id, preview: Attempt.digest(preview, id, input)]
  end

  defp post(params, origin \\ @url) do
    Plug.Test.conn(:post, @url <> "/run", URI.encode_query(params))
    |> put_req_header("origin", origin)
    |> put_req_header("content-type", "application/x-www-form-urlencoded")
    |> Server.call([])
    |> Fixture.await_form()
  end

  defp get(path), do: Plug.Test.conn(:get, @url <> path) |> Server.call([])

  @progress "/plans?spec=demo&plan=demo&run=1"

  defp next_form(task, run \\ 1) do
    page = get("/plans?spec=demo&plan=demo&run=#{run}")
    assert page.status == 200
    assert page.resp_body =~ "Workflow run ##{run}"
    [form] = Regex.scan(~r/<form .*?<\/form>/s, page.resp_body) |> List.flatten()

    params =
      for [_, key, value] <- Regex.scan(~r/name="(\w+)" value="([^"]+)"/, form),
          into: %{},
          do: {key, value}

    assert params["task"] == task
    params
  end

  test "our configured workflows correct rejected specifications and plans before handoff", %{
    tmp_dir: root
  } do
    File.cp_r!("prompts", Path.join(root, "prompts"))

    File.cd!(root, fn ->
      File.write!("agent-talk/concepts.md", "<concepts>")
      File.write!("agent-talk/stack.md", "<stack>")
      File.rm!("agent-talk/spec-demo.md")

      plan = fn workflow ->
        File.write!(@plan, """
        [plan]
        id="demo"
        goal="Draft and review"
        requirements=[]
        acceptance=["Show the audience"]
        [workflows.#{workflow}]
        """)
      end

      plan.("specify")
      assert post(params("specify.review-idea")).status == 303
      idea = History.get(root, 1)
      assert idea.assembled =~ "<idea>"
      refute idea.assembled =~ "<stack>" or idea.assembled =~ "<concepts>"
      File.write!("scenario", "specification")
      assert post(next_form("specify.write-spec")).status == 303
      writer = History.get(root, 2)
      for source <- ~w(<idea> <stack> <concepts>), do: assert(writer.assembled =~ source)
      assert writer.changes == "" and writer.verdict == "OK"
      refute File.exists?("agent-talk/spec-demo.md")
      assert writer.assembled =~ idea.output

      File.write!("scenario", "negative-review")
      review_spec = next_form("specify.review-spec")
      File.write!("agent-talk/concepts.md", "changed")
      assert post(review_spec).status == 422
      File.write!("agent-talk/concepts.md", "<concepts>")
      assert post(review_spec).status == 303
      rejected = History.get(root, 3)
      assert rejected.verdict == "ERR" and rejected.assembled =~ writer.output

      File.write!("scenario", "revised-specification")
      assert post(next_form("specify.write-spec")).status == 303
      revised = History.get(root, 4)
      assert revised.trigger == 3 and revised.feedback == rejected.output
      assert revised.assembled =~ writer.output and revised.assembled =~ rejected.output
      assert revised.output != writer.output
      File.write!("scenario", "normal")
      assert post(next_form("specify.review-spec")).status == 303
      reviewed = History.get(root, 5)
      assert reviewed.verdict == "OK" and reviewed.assembled =~ revised.output

      for attempt <- [rejected, revised, reviewed] do
        assert attempt.changes == ""
        for source <- ~w(<idea> <stack> <concepts>), do: assert(attempt.assembled =~ source)
      end

      assert get(@progress).resp_body =~ "Workflow complete"
      refute File.exists?("agent-talk/spec-demo.md")

      # Simulate the developer selecting the Markdown, not the verdict line.
      [_, spec] = String.split(revised.output, "\n\n", parts: 2)
      File.write!("agent-talk/spec-demo.md", spec)
      plan.("plan-features")
      generate = "plan-features.generate-plans"
      review = "plan-features.review-plans"
      File.write!("scenario", "draft-plans")
      assert post(params(generate)).status == 303
      draft = History.get(root, 6)
      assert draft.assembled =~ spec and draft.assembled =~ "blocked_by"
      refute draft.assembled =~ "## Context: previous-output"
      File.write!("scenario", "negative-review")
      assert post(next_form(review, 2)).status == 303
      failure = History.get(root, 7)
      assert failure.verdict == "ERR" and failure.assembled =~ draft.output
      File.write!("scenario", "revised-plans")
      assert post(next_form(generate, 2)).status == 303
      retry = History.get(root, 8)
      assert retry.trigger == 7 and retry.feedback == failure.output
      assert retry.assembled =~ draft.output and retry.assembled =~ failure.output
      assert retry.assembled =~ "## Context: previous-output (data)"
      refute retry.assembled =~ writer.output
      File.write!("scenario", "normal")
      assert post(next_form(review, 2)).status == 303
      assert History.get(root, 9).assembled =~ retry.output
      assert get("/plans?spec=demo&plan=demo&run=2").resp_body =~ "Workflow complete"
      assert File.read!("agent-talk/spec-demo.md") == spec
      [_, toml, _] = String.split(retry.output, ["```toml\n", "```"])
      File.write!("agent-talk/execution-plans/demo/01-show.toml", toml)
      assert Plan.preview!("demo", "show").plan["goal"] == "Show solo developer"
    end)
  end

  test "one approved workflow carries failed checks and review findings through fresh attempts",
       %{tmp_dir: root} do
    File.cd!(root, fn ->
      File.write!("mise", """
      #!/bin/sh
      test "$*" = 'run verify' || exit 9
      if test "$(wc -l < drafts/report)" -lt 2; then echo 'Missing <version>'; exit 2; fi
      echo 'Version matches'
      """)

      File.chmod!("mise", 0o700)
      System.put_env("PATH", root <> ":" <> System.fetch_env!("PATH"))
      assert post(params(@id)).status == 303
      assert get("/attempts/1").resp_body =~ "/plans?spec=demo&amp;plan=demo&amp;run=1"
      verify = next_form("build.verify")
      assert post(Map.put(verify, "task", "build.review-code")).status == 422
      assert post(Map.put(verify, "run", "99")).status == 422
      assert post(Map.put(verify, "feedback", "invented")).status == 400
      File.write!("mise.toml", "\n# drift", [:append])
      assert post(verify).status == 422
      File.write!("mise.toml", "[tasks.verify]\nrun='false'")
      assert length(History.list(root)) == 1
      assert post(verify).status == 303
      failure = History.get(root, 2)
      assert failure.code == 2 and failure.verdict == "ERR"
      catalog = get("/plans").resp_body
      assert catalog =~ "Last attempt failed"
      assert catalog =~ "1 run · 2 attempts"
      assert catalog =~ ~s(href="/ui/plans?spec=demo&amp;plan=demo&amp;run=1")
      assert catalog =~ ~s(href="/ui/attempts/2")
      refute catalog =~ "<form"
      page = get(@progress).resp_body
      assert page =~ "Retry with findings" and page =~ "Missing &lt;version&gt;"
      assert page =~ ~r/Plan run #1.*Correction ready.*Findings from attempt #2.*Tasks</s

      assert page =~
               ~r/id="next" data-ready="true".*Awaiting approval.*Retry with findings.*Task details/s

      assert page =~ ~r/Task: <strong>build.verify.*Attempt #2 · ERR.*Failed/s
      assert length(Regex.scan(~r/ data-ready="true"/, page)) == 1
      assert post(next_form(@id)).status == 303
      correction = History.get(root, 3)
      assert correction.trigger == 2 and correction.feedback == failure.output
      assert correction.assembled =~ failure.output
      assert post(verify).status == 422
      assert post(next_form("build.verify")).status == 303
      File.write!("scenario", "negative-review")
      assert post(next_form("build.review-code")).status == 303
      review = History.get(root, 5)
      assert review.verdict == "ERR" and review.changes == ""
      assert review.assembled =~ "+updated" and review.assembled =~ "Version matches"

      assert review.assembled =~ "Missing <version>" and
               review.assembled =~ "Acceptance criteria:"

      File.write!("scenario", "normal")
      assert post(next_form(@id)).status == 303
      assert History.get(root, 6).feedback == review.output
      assert post(next_form("build.verify")).status == 303
      assert post(next_form("build.review-code")).status == 303
      done = get(@progress).resp_body
      assert done =~ "Workflow complete"
      refute done =~ "Awaiting approval"
      refute done =~ "<form"
      attempts = Enum.map(1..8, &History.get(root, &1))
      assert Enum.map(attempts, & &1.count) == [1, 1, 2, 2, 1, 3, 3, 2]
      assert Enum.map(attempts, & &1.verdict) == ~w(OK ERR OK OK ERR OK OK OK)
      assert Enum.all?(attempts, &(&1.run == 1 and &1.plan.run == 1 and &1.worktree == root))
      assert length(History.list(root)) == 8
      catalog = get("/plans").resp_body
      assert catalog =~ "1 run · 8 attempts"
      refute catalog =~ "Last attempt failed"
    end)
  end

  test "a check with no output still supplies the failed task and exit code", %{tmp_dir: root} do
    File.cd!(root, fn ->
      File.write!("mise", "#!/bin/sh\nexit 7\n")
      File.chmod!("mise", 0o700)
      System.put_env("PATH", root <> ":" <> System.fetch_env!("PATH"))
      assert post(params(@id)).status == 303
      assert post(next_form("build.verify")).status == 303
      assert get(@progress).resp_body =~ "build.verify failed with exit code 7 and no output."
    end)
  end

  test "stop at the configured attempt limit, with no automatic retry", %{tmp_dir: root} do
    File.cd!(root, fn ->
      File.write!(@plan, ~s(\non_failure={review-idea="check.review-idea"}\n), [:append])
      File.write!("scenario", "negative-review")
      task = "check.review-idea"
      assert post(params(task)).status == 303
      assert post(next_form(task)).status == 303
      third = next_form(task)
      assert post(third).status == 303
      assert get(@progress).resp_body =~ "Attempt limit reached for check.review-idea"
      assert post(third).status == 422
      assert length(History.list(root)) == 3
      assert post(params(task)).status == 303
      assert %{run: 2, count: 1, plan: %{run: 2}} = History.get(root, 4)
      assert get(@progress <> "x").status == 422
    end)
  end

  test "approved preview, dirty before-image, durable evidence and repeatable GET", %{
    tmp_dir: root
  } do
    File.cd!(root, fn ->
      File.mkdir!("drafts")
      File.write!("drafts/report", "dirty\n")
      args = params(@id)
      page = get("/plans?spec=demo&plan=demo").resp_body
      assert page =~ args[:preview] and page =~ "Run task" and page =~ root
      assert History.exclusive(root, fn -> post(args).status end) == 409
      result = post(args)
      assert result.status == 303
      assert ["/attempts/1"] = get_resp_header(result, "location")
      a = History.get(root, 1)
      assert a.verdict == "OK" and a.changes == "modified drafts/report"
      assert a.prompts == ["Edit 🐥"] and a.assembled =~ "context"
      assert a.diff =~ "dirty" and a.diff =~ "+updated"
      assert a.trace =~ "tool_execution_start" and a.output == "OK Fixed <draft>."

      assert a.plan.revision == File.read!(@plan) and
               a.plan.files["agent-talk.toml"] == File.read!("agent-talk.toml")

      {:ok, approved} = Plan.preview!(root, "demo", "demo").inputs[@id]
      assert a.manifest == AgentTalk.Content.definition(approved.manifest)
      assert a.assembled == approved.markdown

      assert a.diff ==
               "--- \"drafts/report\" 100644\n+++ \"drafts/report\" 100644\n dirty\n+updated\n"

      assert a.trace == ~S"""
             {"type": "tool_execution_start", "toolCallId": "c", "toolName": "read", "args": {"path": "idea"}}
             {"type": "tool_execution_end", "toolCallId": "c", "toolName": "read", "result": {"content": []}, "isError": false}
             """

      File.write!("AGENTS.md", "changed")
      File.write!(@plan, "changed")
      assert get("/attempts/1").resp_body =~ "&lt;draft&gt;"
      assert get("/attempts/1").status == 200
      assert History.get(root, 1) == a
      assert length(History.list(root)) == 1
    end)
  end

  test "history and HTML distinguish unavailable cost from a billed zero", %{tmp_dir: root} do
    File.cd!(root, fn ->
      for {mode, id} <- Enum.with_index(~w(unpriced estimate free), 1) do
        File.write!("scenario", mode)
        assert post(params(@id)).status == 303
        assert %{verdict: "OK", cost: cost, currency: currency} = History.get(root, id)
        html = get("/attempts/#{id}").resp_body

        if mode == "free" do
          assert {cost, currency} == {0, "USD"}
          assert html =~ ~r|<dt>Cost</dt>\s*<dd>0\.0</dd>|
          assert html =~ ~r|<dt>Currency</dt>\s*<dd>USD</dd>|
        else
          assert {cost, currency} == {nil, nil}

          for field <- ~w(Cost Currency) do
            assert html =~
                     ~r|<dt>#{field}</dt>\s*<dd><span title="Unavailable" aria-label="Unavailable">—</span></dd>|
          end
        end
      end
    end)
  end

  test "review example before an implementation assignment cannot select ERR", %{tmp_dir: root} do
    check_assignment(root, "develop.implement", "check.review-idea", "normal", "OK")
  end

  test "implementation example before a review assignment cannot select OK", %{tmp_dir: root} do
    check_assignment(root, "check.review-idea", "develop.implement", "negative-review", "ERR")
  end

  defp check_assignment(root, id, example, scenario, expected) do
    File.cd!(root, fn ->
      File.write!(
        @plan,
        String.replace(File.read!(@plan), "workflows.build", "workflows.develop")
      )

      [_, task] = String.split(id, ".")
      key = "[tasks.#{task}]"
      config = File.read!("agent-talk.toml")
      header = "## Assignment: #{example}"

      File.write!(
        "agent-talk.toml",
        String.replace(config, key, key <> "\nadditional_prompts=['#{header}']")
      )

      File.write!("scenario", scenario)
      {:ok, input} = Plan.preview!(root, "demo", "demo").inputs[id]
      assert String.starts_with?(input.markdown, "## Instructions\n\n" <> header)

      assert [%{source: ^id, offset: offset}] =
               Enum.filter(input.manifest, &(&1.kind == "Assignment"))

      assert String.ends_with?(binary_part(input.markdown, 0, offset), "## Assignment: #{id}\n\n")
      assert post(params(id)).status == 303
      attempt = History.get(root, 1)
      assert attempt.assembled == input.markdown
      assert attempt.code == 0 and attempt.status == "completed"
      assert attempt.verdict == expected and String.starts_with?(attempt.output, expected <> " ")
    end)
  end

  test "completed negative review retains questions; violations override the verdict only", %{
    tmp_dir: root
  } do
    File.cd!(root, fn ->
      File.write!("scenario", "negative-review")
      assert post(params("check.review-idea")).status == 303
      a = History.get(root, 1)
      assert a.status == "completed" and a.verdict == "ERR" and a.code == 0
      assert a.output =~ "Who does this product serve?\nRubric: <audience> missing."

      for {mode, id, n} <- [{"sibling", @id, 2}, {"readonly", "check.review-idea", 3}] do
        File.write!("scenario", mode)
        assert post(params(id)).status == 303
        a = History.get(root, n)
        assert a.reason =~ "scope" and a.verdict == "ERR"
        assert a.output =~ "OK"
        File.rm!("drafts-other")
      end
    end)
  end

  test "read-only scope includes empty directories and directory permissions", %{tmp_dir: root} do
    File.cd!(root, fn ->
      File.mkdir!("old")
      File.mkdir!("permissions")
      File.chmod!("permissions", 0o755)
      File.write!("scenario", "directory")
      assert post(params("check.review-idea")).status == 303
      a = History.get(root, 1)
      assert a.output =~ "OK" and a.verdict == "ERR" and a.reason =~ "scope"
      for path <- ~w(empty/ old/ permissions/), do: assert(a.diff =~ path)
    end)
  end

  test "separate store, explicit feedback, timeout and lock release", %{tmp_dir: tree} do
    store = Path.join(tree, "store")
    File.mkdir!(store)

    File.cd!(tree, fn ->
      config =
        File.read!("agent-talk.toml")
        |> String.replace("timeout_seconds = 900", "timeout_seconds = 1")

      File.write!("agent-talk.toml", config)
      File.write!("scenario", "timeout")
      digest = params(@id)[:preview]
      assert Attempt.run!(store, "demo", "demo", @id, digest, worktree: tree) == 1
      a = History.get(store, 1)
      assert a.status == "timed out" and a.verdict == "ERR" and a.worktree == tree
      File.write!("scenario", "normal")
      p = Plan.preview!(tree, "demo", "demo")
      opts = [worktree: tree, run: a.plan.run, trigger: 1, feedback: "Fix scope"]
      input = AgentTalk.Input.assemble!(p, @id, opts)
      digest = Attempt.digest(p, @id, input)
      assert Attempt.run!(store, "demo", "demo", @id, digest, opts) == 2
      a = History.get(store, 2)
      assert a.assembled == input.markdown and a.feedback == "Fix scope" and a.verdict == "OK"
      assert History.list(tree) == []
    end)
  end

  test "exact scopes distinguish symlink targets, deletion, ignored and binary files", %{
    tmp_dir: tree
  } do
    File.cd!(tree, fn ->
      File.write!(".gitignore", "hidden\ntmp/\n")
      File.write!("old", "removed")
      File.ln_s!("old", "link")
      before = Measurements.working_files!(tree)
      File.rm!("link")
      File.rm!("old")
      File.ln_s!("absent", "link")
      File.write!("hidden", <<0, 255>>)
      File.mkdir!("file")
      File.touch!("file/child")
      File.mkdir!("tmp")
      File.touch!("tmp/ignored")
      File.touch!(".agent-talk.sqlite3-other")

      {changes, diff, violations} =
        Measurements.report(before, Measurements.working_files!(tree), [
          "old",
          "link",
          "file",
          "hidden"
        ])

      assert violations == [
               ".agent-talk.sqlite3-other",
               "file/",
               "file/child",
               "tmp/",
               "tmp/ignored"
             ]

      assert changes =~ "deleted old"
      assert diff =~ "-old" and diff =~ "+absent" and diff =~ "-removed"
      assert :binary.match(diff, <<0, 255>>) != :nomatch
    end)
  end

  test "preview freezes referenced mise definitions", %{tmp_dir: tree} do
    File.cd!(tree, fn ->
      args = params(@id)
      File.write!("mise.toml", "[tasks.verify]\nrun='true'")
      assert post(args).status == 422
      assert post(params(@id)).status == 303
      assert History.get(tree, 1).plan.files["mise.toml"] == File.read!("mise.toml")
    end)
  end

  test "writes inside ordinary Git metadata force ERR and preserve the original response", %{
    tmp_dir: tree
  } do
    File.cd!(tree, fn ->
      File.mkdir!(".git")
      File.write!("scenario", "git")
      assert post(params(@id)).status == 303
      a = History.get(tree, 1)
      assert a.verdict == "ERR" and a.output == "OK Fixed <draft>."
      assert a.diff =~ ".git/config" and a.reason =~ "scope"
    end)
  end

  test "linked worktree metadata and ordinary database names are measured", %{tmp_dir: tree} do
    before = Measurements.working_files!(tree)

    for name <- ~w(.git .agent-talk.sqlite3 .agent-talk.sqlite3-journal),
        do: File.write!(Path.join(tree, name), "changed")

    {_, _, violations} = Measurements.report(before, Measurements.working_files!(tree), [])
    assert violations == ~w(.agent-talk.sqlite3 .agent-talk.sqlite3-journal .git)
  end

  test "untrusted fields, stale approvals and unresolved prerequisites fail before launch", %{
    tmp_dir: root
  } do
    File.cd!(root, fn ->
      args = params(@id)
      assert post(args, "https://example.com").status == 403
      assert post(args ++ [model: "oops"]).status == 400

      for id <- ~w(build.verify build.review-code check.implement unknown),
          do: assert(post(Keyword.put(args, :task, id)).status == 422)

      File.write!("AGENTS.md", "changed")
      assert post(args).status == 422
      fresh = params(@id)
      File.write!(@plan, "\n# changed", [:append])
      assert post(fresh).status == 422
      plan = File.read!(@plan)

      for reason <- ["blocked_by=['decision']", "depends_on=['other']"] do
        File.write!(Path.join(Path.dirname(@plan), "other.toml"), "[plan]\nid='other'")
        File.write!(@plan, String.replace(plan, "[plan]", "[plan]\n" <> reason))
        assert post(params(@id)).status == 422
      end

      File.write!(@plan, plan)
      review = params("check.review-idea")
      File.write!(hd(Path.wildcard("prompts/plan/*.md")), "wrong pin")
      result = post(review)
      assert result.status == 422 and result.resp_body =~ "bad SHA-256 pin"
      assert History.list(root) == []
      refute File.exists?("drafts")
    end)
  end
end
