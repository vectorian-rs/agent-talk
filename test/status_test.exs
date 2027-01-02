defmodule AgentTalk.StatusTest do
  use ExUnit.Case
  setup {Fixture, :scratch}
  import ExUnit.CaptureIO
  alias AgentTalk.Server

  defp get_status do
    Plug.Test.conn(:get, "http://localhost/status") |> Server.call([])
  end

  test "project home lists collapsed workflows by phase without starting a task", %{
    tmp_dir: root
  } do
    Fixture.copy(root)

    File.cd!(root, fn ->
      File.write!("mise.toml", "[tasks.verify]\nrun='echo checked'")
      get = fn path -> Plug.Test.conn(:get, "http://localhost" <> path) |> Server.call([]) end
      assert %{status: 302} = redirect = get.("/")
      assert Plug.Conn.get_resp_header(redirect, "location") == ["/ui"]
      home = get.("/ui").resp_body
      assert home =~ ~s(href="/" aria-label="Agent Talk: Project Status")
      assert home =~ "Project settings"
      assert home =~ "Config: <code>#{Path.join(root, "agent-talk.toml")}</code>"
      assert home == get.("/status").resp_body
      assert length(Regex.scan(~r/<details class="workflow">/, home)) == 7
      assert home =~ ~r/Phase: build.*Workflow: <strong>develop.*Workflow: <strong>integrate/s
      refute home =~ ~s(href="/ui/phases?)
      refute home =~ ~s(<details class="workflow" open)
      phase = get.("/ui/phases?phase=build").resp_body
      assert phase =~ "phase=build&amp;workflow=integrate"
      refute phase =~ "<form"
      workflow = get.("/ui/phases?phase=build&workflow=integrate").resp_body
      assert workflow =~ ~s(action="/ui/run")
      assert workflow =~ "integrate.verify"
      refute workflow =~ "review-code"
      assert get.("/ui/phases?phase=deploy&workflow=integrate").status == 404
      assert get.("/ui/phases?phase=unknown").status == 404
      assert get.("/ui/api/version").status == 404
      assert get.("/api/ui").status == 404
      refute File.exists?(".agent-talk.sqlite3")
    end)
  end

  defp text, do: capture_io(fn -> Mix.Tasks.AgentTalk.Status.run([]) end)

  test "both views reload just the three TOMLs and escape configuration in HTML", %{tmp_dir: root} do
    pins = Fixture.copy(root)

    File.cd!(root, fn ->
      assert %{status: 200, resp_body: html} = get_status()
      assert html =~ "<title>Agent Talk: Project Status</title>"
      assert html =~ ~s(<input type="checkbox" aria-label="Override system theme">)
      assert html =~ ~s(<svg class="light")
      assert html =~ ~s(<svg class="dark")
      assert html =~ ~s(popovertarget="project-menu" title="#{root}")

      assert html =~
               ~s(aria-label="Project: #{Path.basename(root)}"><span>#{Path.basename(root)}</span>)

      assert html =~ ~s(aria-hidden="true">✓</span> #{Path.basename(root)}</span></div>)
      refute html =~ "This server shows one worktree"
      assert html =~ ~s(href="/ui" aria-current="page">Settings)
      assert length(Regex.scan(~r/<article>/, html)) == 3
      assert length(Regex.scan(~r/<details class="workflow">/, html)) == 7
      [visible, _] = String.split(html, "<details", parts: 2)
      assert visible =~ "<h2>Project settings</h2>"
      assert visible =~ "<dd>gpt-6.3-astra</dd>"
      assert visible =~ ~r/<dt>Max concurrent tasks<\/dt>\s*<dd>3<\/dd>/

      for path <- [pins["workflows"], pins["tasks"]] do
        assert visible =~ ~s(<span title="#{path}">#{Path.basename(path)}</span>)
      end

      cli = text()
      assert cli =~ "max_concurrent_tasks = 3"

      assert cli =~
               ~r/plan.*build.*develop.*implement +agent.*verify +command +ERR → implement.*review-code +agent +ERR → implement.*integrate.*verify +command.*deploy.*smoke +command +ERR → rollback.*Recovery only.*rollback +command/s

      [_, plan, build, deploy] = String.split(html, "<article>")
      assert plan =~ "Phase: plan"
      assert plan =~ "3 workflows"

      assert Regex.scan(~r/Workflow: <strong>([^<]+)<\/strong>/, plan, capture: :all_but_first) ==
               [["onboarding"], ["plan-features"], ["specify"]]

      assert plan =~
               ~r/Workflow: <strong>onboarding.*1 task.*Task: <strong>onboard-project.*Executor: agent/s

      assert plan =~ ~r|Type: file\nPath: prompts/plan/onboard-project-[a-f0-9]{12}\.md|
      assert plan =~ "Type: inline\nText: Review the latest draft"
      assert plan =~ ~r|Type: file\nPath: prompts/plan/review-specification-[a-f0-9]{12}\.md|
      assert plan =~ ~r/Task: <strong>review-spec.*On failure: write-spec/s

      assert build =~
               ~r/Phase: build.*Workflow: <strong>develop.*Input files.*AGENTS.md.*agent-talk\/spec-{name}.md/s

      assert build =~
               ~r/implement.*verify.*Executor: command.*On failure: implement.*mise run verify.*review-code.*On failure: implement.*integrate.*verify/s

      assert deploy =~
               ~r/Phase: deploy.*smoke.*On failure: rollback.*Recovery only.*Task: <strong>rollback/s

      refute html =~ "%{"
      refute html =~ "=&gt;"

      for view <- [cli, html] do
        assert view =~ "3 phases, 7 workflows, 15 task definitions"
        assert view =~ "gpt-6.3-astra"
        assert view =~ "prompts/build/implement-code-"
        assert view =~ "release:rollback"
      end

      pin =
        Fixture.repin(root, pins["workflows"], &String.replace(&1, ~s("build"), ~s("<script>")))

      assert text() =~ "\n<script>\n"
      assert %{status: 200, resp_body: updated} = get_status()
      assert updated =~ pin
      assert updated =~ "&lt;script&gt;"
      refute updated =~ "<script>"

      assert Enum.sort(Path.wildcard("**/*") |> Enum.filter(&File.regular?/1)) ==
               Enum.sort(["agent-talk.toml", pin, pins["tasks"]])
    end)
  end

  test "configuration errors reach both interfaces as text", %{tmp_dir: root} do
    File.cd!(root, fn ->
      assert_raise Mix.Error, ~r/agent-talk.toml/, fn -> text() end
      response = get_status()
      assert response.status == 500
      assert response.resp_body =~ "agent-talk.toml"
      assert ["text/plain" <> _] = Plug.Conn.get_resp_header(response, "content-type")
    end)
  end
end
