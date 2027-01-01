defmodule AgentTalk.Harness do
  @moduledoc """
  Run one executable with literal arguments in a dedicated BEAM process.
  Each invocation owns one Port. The native helper handles deadlines and process cleanup.
  """

  defmodule Result do
    @moduledoc "One process outcome. An exit code is not an agent verdict."
    @enforce_keys [:status, :stdout, :stderr, :duration_ms]
    defstruct @enforce_keys

    @type t(output) :: %__MODULE__{
            status: {:exit, byte()} | :timeout | {:error, String.t()},
            stdout: output,
            stderr: binary(),
            duration_ms: non_neg_integer()
          }
  end

  @doc """
  Return binary stdout and stderr plus `{:exit, code}`, `:timeout` or `{:error, reason}`.
  Supply `:cd` and a `:timeout` in milliseconds. Use `stderr: :merge` only for a
  combined transcript; in that mode stderr is empty. No shell is involved.
  """
  @spec run(Path.t(), [String.t()], keyword()) :: Result.t(binary())
  def run(exe, args, opts) do
    stream(exe, args, opts, [], &[&2, &1], &IO.iodata_to_binary/1)
  end

  @doc "Fold stdout chunks and finalize the accumulator in the Port owner before returning it."
  @spec stream(Path.t(), [String.t()], keyword(), acc, (binary(), acc -> acc)) :: Result.t(acc)
        when acc: term()
  @spec stream(Path.t(), [String.t()], keyword(), acc, (binary(), acc -> acc), (acc -> output)) ::
          Result.t(output)
        when acc: term(), output: term()
  def stream(exe, args, opts, initial, consume, finish \\ &Function.identity/1) do
    start = System.monotonic_time(:millisecond)
    deadline = start + Keyword.fetch!(opts, :timeout)

    isolated(fn ref ->
      port = open(exe, args, opts, max(0, deadline - System.monotonic_time(:millisecond)))
      {status, out, err} = collect(port, ref, consume, initial, [], nil)

      %Result{
        status: status,
        stdout: finish.(out),
        stderr: IO.iodata_to_binary(err),
        duration_ms: System.monotonic_time(:millisecond) - start
      }
    end)
  end

  @doc "Translate a process outcome to the execution status, exit code and failure reason used in history."
  def outcome(%Result{status: {:exit, code}}), do: {"completed", code, nil}
  def outcome(%Result{status: :timeout}), do: {"timed out", nil, "Task timed out"}
  def outcome(%Result{status: {:error, reason}}), do: {"failed to execute", nil, reason}

  # The task owns the Port, so exiting also closes it on cancellation or parser failure.
  defp isolated(run) do
    owner = self()

    task =
      Task.async(fn ->
        try do
          run.(Process.monitor(owner))
        rescue
          error -> {:raise, error, __STACKTRACE__}
        end
      end)

    case Task.await(task, :infinity) do
      {:raise, error, stack} -> reraise error, stack
      result -> result
    end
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
        exit(:normal)

      {^port, {:data, <<0, chunk::binary>>}} when is_nil(status) ->
        collect(port, ref, consume, consume.(chunk, out), err, nil)

      {^port, {:data, <<4, chunk::binary>>}} when is_nil(status) ->
        collect(port, ref, consume, out, [err, chunk], nil)

      {^port, {:data, frame}} when is_nil(status) ->
        collect(port, ref, consume, out, err, status(frame))

      {^port, {:exit_status, n}} ->
        result = if n == 0 && status, do: status, else: {:error, "agent-talk-exec stopped (#{n})"}
        {result, out, err}
    end
  end

  defp status(<<1, code>>), do: {:exit, code}
  defp status(<<2>>), do: :timeout
  defp status(<<3, reason::binary>>), do: {:error, reason}
end
