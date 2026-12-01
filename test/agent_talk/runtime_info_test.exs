defmodule AgentTalk.RuntimeInfoTest do
  use ExUnit.Case, async: false
  alias AgentTalk.RuntimeInfo
  @moduletag :tmp_dir

  test "report uses the running application's build version and loaded dependencies" do
    info = RuntimeInfo.report()
    assert info.version == to_string(Application.spec(:agent_talk, :vsn))
    assert info.version == RuntimeInfo.build_version()
    assert info.version == Mix.Project.config()[:version]
    assert info.version =~ ~r/\A0\.3\.0\+(?:[a-f0-9]{12}(?:\.dirty)?|unknown)\z/

    if info.commit == "unknown" do
      assert info.dirty == nil
    else
      assert info.version == "0.3.0+#{info.commit}#{if info.dirty, do: ".dirty", else: ""}"
      assert is_boolean(info.dirty)
    end

    assert Enum.sort(Map.keys(info.dependencies)) ==
             Enum.sort([:anubis_mcp, :phoenix, :phoenix_live_view, :plug, :db_connection])

    for {app, version} <- info.dependencies do
      assert version == to_string(Application.spec(app, :vsn))
      assert RuntimeInfo.summary() =~ "#{app}=#{version}"
    end

    assert RuntimeInfo.summary() =~ "AgentTalk v#{info.version}"
  end

  test "runtime reporting does not depend on the current directory or Git", %{tmp_dir: dir} do
    running = RuntimeInfo.report()
    File.cd!(dir, fn -> assert RuntimeInfo.report() == running end)
  end

  test "an archived source tree does not borrow its parent repository's identity", %{tmp_dir: dir} do
    source = Path.join(dir, "archive")
    File.mkdir!(source)
    File.cp!(Path.expand("../../mix.exs", __DIR__), Path.join(source, "mix.exs"))
    assert {_, 0} = System.cmd("git", ["init", "-q"], cd: dir)

    assert {_, 0} =
             System.cmd(
               "git",
               [
                 "-c",
                 "user.name=Fixture",
                 "-c",
                 "user.email=fixture@example.invalid",
                 "commit",
                 "--allow-empty",
                 "-qm",
                 "fixture"
               ],
               cd: dir
             )

    assert {output, 0} =
             System.cmd(
               "elixir",
               [
                 "-e",
                 "Mix.start(); Code.compile_file(\"mix.exs\"); IO.puts(AgentTalk.MixProject.project()[:version])"
               ],
               cd: source,
               stderr_to_stdout: true
             )

    assert String.trim(output) == "0.3.0+unknown"
  end
end
