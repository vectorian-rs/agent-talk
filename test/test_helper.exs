ExUnit.start()

defmodule Fixture do
  # ExUnit's :tmp_dir tag writes to ./tmp even when TMPDIR is external.
  # Resolve symlinks once before concurrent tests; approvals bind to File.cwd!().
  @scratch_root File.cd!(System.tmp_dir!(), &File.cwd!/0)

  def scratch(_) do
    name = "agent-talk-test-" <> Base.url_encode64(:crypto.strong_rand_bytes(12))
    root = Path.join(@scratch_root, name)
    File.mkdir!(root)
    ExUnit.Callbacks.on_exit(fn -> File.rm_rf!(root) end)
    %{tmp_dir: root}
  end

  def eventually(fun) do
    Enum.find_value(1..500, fn _ ->
      fun.() ||
        (
          Process.sleep(20)
          nil
        )
    end) || raise "Attempt did not finish"
  end

  def await_form(response) do
    case Plug.Conn.get_resp_header(response, "location") do
      ["/attempts/" <> id] ->
        eventually(fn -> AgentTalk.History.get(File.cwd!(), id).status != "running" end)

      _ ->
        :ok
    end

    response
  end

  def copy(root) do
    File.cp!("agent-talk.toml", Path.join(root, "agent-talk.toml"))
    pins = File.read!("agent-talk.toml") |> TomlElixir.decode!() |> Map.fetch!("definitions")

    for {_, path} <- pins do
      File.mkdir_p!(Path.join(root, Path.dirname(path)))
      File.cp!(path, Path.join(root, path))
    end

    pins
  end

  def repin(root, path, change) do
    old = Path.join(root, path)
    data = change.(File.read!(old))
    hash = :crypto.hash(:sha256, data) |> Base.encode16(case: :lower) |> String.slice(0, 12)
    pin = String.replace(path, ~r/[a-f0-9]{12}\.toml$/, "#{hash}.toml")
    File.rm!(old)
    File.write!(Path.join(root, pin), data)
    config = Path.join(root, "agent-talk.toml")
    File.write!(config, String.replace(File.read!(config), path, pin))
    pin
  end
end
