ExUnit.start()

defmodule Fixture do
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
