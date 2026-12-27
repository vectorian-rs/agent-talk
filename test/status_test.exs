defmodule AgentTalk.StatusTest do
  use ExUnit.Case
  import ExUnit.CaptureIO
  alias AgentTalk.Server

  defp get_status do
    Plug.Test.conn(:get, "/status") |> Server.call([])
  end

  defp text, do: capture_io(fn -> Mix.Tasks.AgentTalk.Status.run([]) end)

  @tag :tmp_dir
  test "both views reload just the three TOMLs and escape configuration in HTML", %{tmp_dir: root} do
    pins = Fixture.copy(root)

    File.cd!(root, fn ->
      assert %{status: 200, resp_body: html} = get_status()
      assert html =~ "<details>"
      cli = text()

      for line <- String.split(cli, "\n", trim: true) do
        assert html =~ Plug.HTML.html_escape(String.trim(line))
      end

      for view <- [cli, html] do
        assert view =~ "3 phases, 7 workflows, 15 task definitions"

        assert view =~
                 ~r/plan.*build.*develop.*implement +agent.*verify +command +ERR → implement.*review-code +agent +ERR → implement.*integrate.*verify +command.*deploy.*smoke +command +ERR → rollback.*Recovery only.*rollback +command/s

        assert view =~ "max_concurrent_tasks = 3"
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

  @tag :tmp_dir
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
