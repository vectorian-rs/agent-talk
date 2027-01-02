defmodule AgentTalk.PlansPageTest do
  use ExUnit.Case
  setup {Fixture, :scratch}
  alias AgentTalk.Server

  defp get(path, status \\ 200) do
    conn = Plug.Test.conn(:get, "http://127.0.0.1" <> path) |> Server.call([])
    assert conn.status == status
    conn.resp_body
  end

  test "status and assembled inputs are local like attempt evidence" do
    for path <- ["/status", "/plans", "/plans?spec=mvp&plan=project-status"] do
      conn = Plug.Test.conn(:get, "http://127.0.0.1" <> path)

      for other <- [%{conn | remote_ip: {10, 0, 0, 2}}, %{conn | host: "other"}] do
        assert Server.call(other, []).status == 404
      end
    end
  end

  test "from project status to the plan, its prerequisite and a blocker" do
    assert get("/status") =~ ~s(href="/ui/plans">Progress)
    catalog = get("/plans")
    assert catalog =~ "Spec: mvp"
    assert catalog =~ ~s(href="/ui/plans?spec=mvp&amp;plan=plan-preview")
    assert catalog =~ "Blocked: Decide which Markdown is accepted"
    assert catalog =~ "With prerequisites"
    assert catalog =~ ~s(href="/ui/plans" aria-current="page">Execution plans)

    page = get("/plans?spec=mvp&plan=plan-preview")
    assert page =~ "Plan: plan-preview"
    assert page =~ ~s(href="/ui/plans?spec=mvp&amp;plan=project-status")
    assert page =~ "Acceptance checks"

    assert page =~
             ~r/Task: .*develop.implement.*Task: .*develop.verify.*Task: .*develop.review-code/s

    assert page =~ "Depends on: develop.verify"
    assert page =~ "On failure: develop.implement"
    assert page =~ "mise run verify"
    assert page =~ ~r/SHA-256: [a-f0-9]{64}/
    assert page =~ ~s(href="/ui/plans">← All execution plans)
    assert get("/plans?spec=mvp&plan=review-artifacts") =~ "Decide which Markdown is accepted"
    assert Server.call(Plug.Test.conn(:post, "/plans"), []).status == 404
  end

  test "only agents offer escaped input; no execution or history on refresh", %{tmp_dir: root} do
    Fixture.copy(root)
    File.cp_r!("prompts", Path.join(root, "prompts"))

    File.cd!(root, fn ->
      File.write!("mise.toml", "[tasks.verify]\nrun = 'touch executed'")

      File.write!(
        "agent-talk.toml",
        "\n[tasks.implement]\nprompt = '</pre><script>alert(1)</script>'",
        [:append]
      )

      for file <- ~w(AGENTS.md agent-talk/spec-demo.md agent-talk/stack.md), do: File.touch!(file)
      File.mkdir_p!("agent-talk/execution-plans/demo")

      File.write!("agent-talk/execution-plans/demo/01-test.toml", """
      [plan]
      id = "test"
      goal = "Example"
      requirements = ["A"]
      acceptance = ["B"]
      [workflows.develop]
      """)

      url = "/plans?spec=demo&plan=test"
      page = get(url)
      assert page == get(url)
      [_, agent, command, review] = String.split(page, "Task: <strong>")
      assert agent =~ ~r/Awaiting approval.*Run task.*Task details.*Preview input/s
      refute command =~ "Run task"
      refute review =~ "Run task"
      assert agent =~ "Input manifest"
      assert agent =~ ~r/<pre.*&lt;script&gt;.*## Assignment.*## Result.*<\/pre>/s
      refute page =~ "<script>"
      refute command =~ "Preview input"
      assert review =~ "evidence is unavailable"
      refute File.exists?("executed")
      refute File.exists?(".agent-talk.sqlite3")
    end)
  end

  test "missing plans, escaped metadata and resolution errors do not break status", %{
    tmp_dir: root
  } do
    Fixture.copy(root)

    File.cd!(root, fn ->
      assert get("/plans") =~ "No execution plans found"
      File.mkdir_p!("agent-talk/execution-plans/demo")

      File.write!("agent-talk/execution-plans/demo/01-first.toml", """
      [plan]
      id = "a&b"
      goal = "<script>"
      requirements = ["A"]
      acceptance = ["B"]
      [workflows.bad]
      uses = "<missing>"
      """)

      catalog = get("/plans")
      assert catalog =~ "a&amp;b"
      assert catalog =~ "plan=a%26b"
      assert catalog =~ "&lt;script&gt;"
      error = get("/plans?spec=demo&plan=a%26b", 422)
      assert error =~ "unknown workflow &lt;missing&gt;"
      assert error =~ "All execution plans"
      assert get("/plans?spec=..&plan=bad", 422) =~ "Cannot preview plan"
      assert get("/plans?plan=bad", 400) =~ "Choose a spec and a plan"
      File.write!("agent-talk/execution-plans/demo/01-first.toml", "[invalid")
      assert get("/plans", 422) =~ "Cannot preview plan"
      assert get("/status") =~ "Project settings"
    end)
  end
end
