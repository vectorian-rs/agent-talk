System.put_env("AGENT_TALK_BUILD", "test")
ExUnit.start()

defmodule AgentTalk.TestConfig do
  def create(dir) do
    # ExUnit's :tmp_dir is inside the repository. Credentials must live outside it.
    {tmp, 0} = System.cmd("/bin/pwd", ["-P"], cd: System.tmp_dir!())

    private =
      Path.join(
        String.trim_trailing(tmp, "\n"),
        "agent-talk-" <> Base.hex_encode32(:crypto.strong_rand_bytes(12))
      )

    File.mkdir!(private)
    ExUnit.Callbacks.on_exit(fn -> File.rm_rf!(private) end)
    File.chmod!(private, 0o700)
    path = Path.join(private, "config.json")

    projects =
      Map.new([{"p1", "a1", "elixir"}, {"p2", "a2", "rust"}], fn {id, profile, stack} ->
        root = Path.join(dir, id)
        File.mkdir!(root)

        {id,
         %{
           "directory" => root,
           "targets" => %{"api" => [stack]},
           "tools" => ["rg"],
           "profiles" => %{
             profile => %{"executable" => "/bin/cat", "args" => [], "timeout_ms" => 5000}
           }
         }}
      end)

    config = %{"token" => String.duplicate("deadbeef", 8), "projects" => projects}
    File.write!(path, JSON.encode!(config))
    File.chmod!(path, 0o600)
    {path, config}
  end
end
