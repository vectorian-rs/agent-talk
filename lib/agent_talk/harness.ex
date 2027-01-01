defmodule AgentTalk.Harness do
  @moduledoc """
  Run one executable with literal arguments in a dedicated BEAM process.
  Each invocation owns one Port. The native helper handles deadlines and process cleanup.
  """

  @doc """
  Return binary stdout and stderr plus `{:exit, code}`, `:timeout` or `{:error, reason}`.
  Supply `:cd` and a `:timeout` in milliseconds. Use `stderr: :merge` only for a
  combined transcript; in that mode stderr is empty. No shell is involved.
  """
  def run(exe, args, opts) do
    result = stream(exe, args, opts, [], &[&2, &1])
    %{result | stdout: IO.iodata_to_binary(result.stdout)}
  end

  @doc "Fold stdout chunks in the Port owner. Return the accumulator instead of raw stdout."
  def stream(exe, args, opts, initial, consume) do
    owner = self()
    deadline = System.monotonic_time(:millisecond) + Keyword.fetch!(opts, :timeout)

    task = Task.async(fn -> invoke(owner, deadline, exe, args, opts, initial, consume) end)

    case Task.await(task, :infinity) do
      {:raise, error, stack} -> reraise error, stack
      result -> result
    end
  end

  defp invoke(owner, deadline, exe, args, opts, initial, consume) do
    ref = Process.monitor(owner)
    timeout = max(0, deadline - System.monotonic_time(:millisecond))
    port = open(exe, args, opts, timeout)

    try do
      collect(port, ref, consume, initial, [], nil)
    after
      if Port.info(port), do: Port.close(port)
    end
  rescue
    # Keep launch and parser errors catchable by the calling adapter.
    error -> {:raise, error, __STACKTRACE__}
  end

  defp open(exe, args, opts, timeout) do
    helper = Application.app_dir(:agent_talk, "priv/agent-talk-exec")
    mode = Keyword.get(opts, :stderr, :split)

    Port.open({:spawn_executable, helper}, [
      :binary,
      :exit_status,
      {:packet, 4},
      cd: Keyword.fetch!(opts, :cd),
      env: opts[:env] || [],
      args: [Integer.to_string(timeout), Atom.to_string(mode), exe | args]
    ])
  end

  defp collect(port, ref, consume, out, err, status) do
    receive do
      {:DOWN, ^ref, :process, _, _} ->
        :cancelled

      {^port, {:data, <<0, chunk::binary>>}} when is_nil(status) ->
        collect(port, ref, consume, consume.(chunk, out), err, nil)

      {^port, {:data, <<4, chunk::binary>>}} when is_nil(status) ->
        collect(port, ref, consume, out, [err, chunk], nil)

      {^port, {:data, frame}} when is_nil(status) ->
        collect(port, ref, consume, out, err, status(frame))

      {^port, {:exit_status, n}} ->
        result = if n == 0 && status, do: status, else: {:error, "agent-talk-exec stopped (#{n})"}
        %{status: result, stdout: out, stderr: IO.iodata_to_binary(err)}
    end
  end

  defp status(<<1, code>>), do: {:exit, code}
  defp status(<<2>>), do: :timeout
  defp status(<<3, reason::binary>>), do: {:error, reason}
end
