defmodule AgentTalk.AttemptTest do
  use ExUnit.Case
  import Plug.Conn
  alias AgentTalk.{Attempt, History, Measurements, Plan, Server}
  @moduletag :tmp_dir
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
  end

  defp get(path), do: Plug.Test.conn(:get, @url <> path) |> Server.call([])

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

  test "completed negative review retains questions; violations override the verdict only", %{
    tmp_dir: root
  } do
    File.cd!(root, fn ->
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

  @tag :tmp_dir
  test "exact scopes distinguish symlink targets, deletion, ignored and binary files", %{
    tmp_dir: tree
  } do
    File.cd!(tree, fn ->
      File.write!(".gitignore", "hidden\n")
      File.write!("old", "removed")
      File.ln_s!("old", "link")
      before = Measurements.working_files!(tree)
      File.rm!("link")
      File.rm!("old")
      File.ln_s!("absent", "link")
      File.write!("hidden", <<0, 255>>)
      File.mkdir!("file")
      File.touch!("file/child")
      File.touch!(".agent-talk.sqlite3-other")

      {changes, diff, violations} =
        Measurements.report(before, Measurements.working_files!(tree), [
          "old",
          "link",
          "file",
          "hidden"
        ])

      assert violations == [".agent-talk.sqlite3-other", "file/", "file/child"]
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
