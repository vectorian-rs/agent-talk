defmodule AgentTalk.OS do
  @moduledoc "Unix operations for credential checks, snapshots and private stream pipes."
  @on_load :load

  defp load do
    path = Application.app_dir(:agent_talk, "native/agent_talk_native")
    :erlang.load_nif(String.to_charlist(path), 0)
  end

  def effective_uid, do: :erlang.nif_error(:nif_not_loaded)
  def realpath(_path), do: :erlang.nif_error(:nif_not_loaded)
  def mkfifo(_path), do: :erlang.nif_error(:nif_not_loaded)
end
