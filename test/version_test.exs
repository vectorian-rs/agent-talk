defmodule AgentTalk.VersionTest do
  use ExUnit.Case
  setup {Fixture, :scratch}
  alias AgentTalk.Server

  test "API and settings show the running version without creating history", %{tmp_dir: root} do
    Fixture.copy(root)
    version = to_string(Application.spec(:agent_talk, :vsn))

    File.cd!(root, fn ->
      api = Server.call(Plug.Test.conn(:get, "http://localhost/api/version"), [])
      assert api.status == 200
      assert ["application/json" <> _] = Plug.Conn.get_resp_header(api, "content-type")
      assert JSON.decode!(api.resp_body) == %{"version" => version}

      page = Server.call(Plug.Test.conn(:get, "http://localhost/status"), [])
      assert page.status == 200
      [settings, _] = String.split(page.resp_body, "</section>", parts: 2)
      assert settings =~ "Project settings"
      assert settings =~ "Version: #{Plug.HTML.html_escape(version)}"
      refute File.exists?(".agent-talk.sqlite3")
    end)
  end

  test "version rejects nonlocal hosts and clients" do
    conn = Plug.Test.conn(:get, "http://localhost/api/version")
    assert Server.call(%{conn | host: "example.org"}, []).status == 404
    assert Server.call(%{conn | remote_ip: {192, 0, 2, 1}}, []).status == 404
  end
end
