defmodule AgentTalk.RuntimeInfo do
  @moduledoc "Public build identity and versions of loaded runtime dependencies."

  @dependencies [:anubis_mcp, :phoenix, :phoenix_live_view, :plug, :db_connection]

  def report do
    version = application_version(:agent_talk)
    {commit, dirty} = build_identity(version)

    %{
      version: version,
      commit: commit,
      dirty: dirty,
      dependencies: Map.new(@dependencies, &{&1, application_version(&1)})
    }
  end

  def summary do
    info = report()
    build = if info.dirty == nil, do: "unknown", else: if(info.dirty, do: "dirty", else: "clean")

    dependencies =
      Enum.map_join(Enum.sort(info.dependencies), ", ", fn {app, vsn} -> "#{app}=#{vsn}" end)

    "AgentTalk v#{info.version}; build: #{build}; runtime dependencies: #{dependencies}"
  end

  defp application_version(app), do: to_string(Application.spec(app, :vsn) || "unknown")

  defp build_identity(version) do
    case Regex.run(~r/\+([a-f0-9]{12})(\.dirty)?\z/, version) do
      [_, commit] -> {commit, false}
      [_, commit, ".dirty"] -> {commit, true}
      _ -> {"unknown", nil}
    end
  end
end
