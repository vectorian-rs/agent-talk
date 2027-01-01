defmodule AgentTalk.Exec do
  @moduledoc "Stream one supervised OS process. Only the helper writes port frames."

  def run(exe, args, opts, acc, consume) do
    helper = Application.app_dir(:agent_talk, "priv/agent-talk-exec")
    timeout = max(0, opts[:timeout])

    port =
      Port.open({:spawn_executable, helper}, [
        :binary,
        :exit_status,
        {:packet, 4},
        cd: opts[:cd],
        env: opts[:env] || [],
        args: [Integer.to_string(timeout), Atom.to_string(opts[:stderr]), exe | args]
      ])

    try do
      collect(port, acc, consume, nil)
    after
      if Port.info(port), do: Port.close(port)
    end
  end

  defp collect(port, acc, consume, result) do
    receive do
      {^port, {:data, <<0, chunk::binary>>}} when is_nil(result) ->
        collect(port, consume.(chunk, acc), consume, nil)

      {^port, {:data, frame}} when is_nil(result) ->
        collect(port, acc, consume, status(frame))

      {^port, {:exit_status, 0}} when not is_nil(result) ->
        {result, acc}

      {^port, {:exit_status, n}} ->
        {{:error, "agent-talk-exec stopped (#{n})"}, acc}
    end
  end

  defp status(<<1, code>>), do: {:exit, code}
  defp status(<<2>>), do: :timeout
  defp status(<<3, reason::binary>>), do: {:error, reason}
end
