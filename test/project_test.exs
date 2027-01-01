defmodule AgentTalk.ProjectTest do
  use ExUnit.Case
  alias AgentTalk.Project

  setup {Fixture, :scratch}
  setup %{tmp_dir: root}, do: %{root: root, pins: Fixture.copy(root)}

  test "overrides replace lists and retain other defaults", %{root: root} do
    File.write!(
      Path.join(root, "agent-talk.toml"),
      """

      [tasks.verify]
      command = ["check"]
      max_attempts = 1
      """,
      [:append]
    )

    {"build", workflows} = Enum.at(Project.load!(root).phases, 1)
    {"develop", settings, [_, verify, _], []} = List.keyfind(workflows, "develop", 0)
    assert hd(settings["files"]) == %{"path" => "AGENTS.md"}

    assert {"verify", "command", "implement",
            %{"command" => ["check"], "max_attempts" => 1, "timeout_seconds" => 900}} = verify
  end

  test "both pins cover exact bytes and errors identify missing files", %{root: root, pins: pins} do
    for path <- Map.values(pins) do
      file = Path.join(root, path)
      original = File.read!(file)
      File.write!(file, original <> "\n")

      assert_raise ArgumentError, ~r/#{Regex.escape(path)}.*SHA-256/, fn ->
        Project.load!(root)
      end

      File.rm!(file)

      assert_raise ArgumentError, ~r/#{Regex.escape(path)}.*no such file/, fn ->
        Project.load!(root)
      end

      File.write!(file, original)
    end
  end

  test "invalid TOML names the repinned file", %{root: root, pins: pins} do
    path = Fixture.repin(root, pins["tasks"], fn _ -> "[broken" end)

    assert_raise ArgumentError, ~r/#{Regex.escape(path)}.*invalid TOML/, fn ->
      Project.load!(root)
    end
  end

  test "rejects a symlink outside the project", %{root: root, pins: pins} do
    file = Path.join(root, pins["tasks"])
    File.rm!(file)
    File.ln_s!(Path.expand(pins["tasks"]), file)
    assert_raise ArgumentError, ~r/outside project/, fn -> Project.load!(root) end
  end

  for {key, value} <- [
        {"phase", ~s("missing")},
        {"tasks", ~s(["missing"])},
        {"recovery", ~s(["missing"])},
        {"on_failure", ~s({ verify = "missing" })}
      ] do
    test "unknown reference in #{key}", %{root: root} do
      File.write!(Path.join(root, "agent-talk.toml"), "\n#{unquote(key)} = #{unquote(value)}\n", [
        :append
      ])

      assert_raise ArgumentError, ~r/unknown .*missing/, fn -> Project.load!(root) end
    end
  end
end
